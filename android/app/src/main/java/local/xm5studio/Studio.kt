package local.xm5studio

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import kotlinx.coroutines.Job
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import local.xm5studio.audio.OutputInfo
import local.xm5studio.audio.OutputMonitor
import local.xm5studio.audio.PhoneEq
import local.xm5studio.core.AppSettings
import local.xm5studio.core.BuiltInPresets
import local.xm5studio.core.EffectScope
import local.xm5studio.core.EqEngineKind
import local.xm5studio.core.EqPreset
import local.xm5studio.core.GenreCategory
import local.xm5studio.core.GenreClassifier
import local.xm5studio.core.HeadphoneEqMapping
import local.xm5studio.headphones.HeadphoneSession
import local.xm5studio.headphones.NoiseMode
import local.xm5studio.headphones.RfcommTransport
import local.xm5studio.music.GenreLookup
import local.xm5studio.music.MediaListenerService
import local.xm5studio.music.NowPlaying
import org.json.JSONArray
import org.json.JSONObject

data class GenreResult(val trackKey: String, val raw: String, val category: GenreCategory, val source: String)

data class EngineStatus(val headline: String, val detail: String, val level: Level) {
    enum class Level { OK, IDLE, WARN }
}

data class Permissions(val notificationAccess: Boolean = false, val bluetooth: Boolean = false, val notifications: Boolean = false)

data class UiState(
    val presets: List<EqPreset> = emptyList(),
    val selectedId: String = BuiltInPresets.SONY_REFERENCE,
    val working: EqPreset = BuiltInPresets.customDefault,
    /** Why auto-EQ picked (or didn't pick) the current preset; null when the user chose it. */
    val autoReason: String? = null,
    val autoChosen: Boolean = false,
    val trackOverride: Boolean = false,
    val settings: AppSettings = AppSettings(),
    val output: OutputInfo = OutputInfo.SPEAKER,
    val nowPlaying: NowPlaying? = null,
    val genre: GenreResult? = null,
    val resolvingGenre: Boolean = false,
    val engine: EngineStatus = EngineStatus("ENGINE OFF", "", EngineStatus.Level.IDLE),
    val headphones: HeadphoneSession.State? = null,
    val genreMapping: Map<String, String> = emptyMap(),
    val permissions: Permissions = Permissions(),
) {
    fun preset(id: String?) = presets.firstOrNull { it.id == id }
    val effectivePreamp: Double get() = local.xm5studio.core.Response.effectivePreamp(working, settings.autoHeadroom)
}

/**
 * The app's single source of truth. Everything runs on the main thread; services and UI call in here.
 *
 * Mirrors the Mac AppModel + MusicController: a preset per output device, auto-EQ that temporarily picks
 * a preset by genre (never overwriting the device's saved preset), and manual picks during auto-EQ
 * remembered for that song.
 */
@SuppressLint("StaticFieldLeak")   // holds the application context only
object Studio {
    private lateinit var ctx: Context
    private val scope = MainScope()
    private val _ui = MutableStateFlow(UiState())
    val ui: StateFlow<UiState> = _ui.asStateFlow()
    private inline fun update(f: (UiState) -> UiState) { _ui.value = f(_ui.value) }

    private lateinit var prefs: android.content.SharedPreferences
    private lateinit var phoneEq: PhoneEq
    private lateinit var outputs: OutputMonitor
    private lateinit var lookup: GenreLookup
    private var devicePresets = mutableMapOf<String, String>()
    private var trackOverrides = mutableMapOf<String, String>()
    private var session: HeadphoneSession? = null
    private var sessionJob: Job? = null
    private var resolveJob: Job? = null
    private var saveJob: Job? = null
    private var uiVisible = false
    /** True once we've written the headphones' onboard EQ, so switching back to the phone engine flattens it. */
    private var headphoneEqDirty = false

    fun init(context: Context) {
        if (::ctx.isInitialized) return
        ctx = context.applicationContext
        prefs = ctx.getSharedPreferences("studio", Context.MODE_PRIVATE)
        lookup = GenreLookup(ctx)
        phoneEq = PhoneEq { refreshEngineStatus() }

        val custom = readArray("customPresets").mapNotNull { EqPreset.fromJson(it) }
        val presets = BuiltInPresets.factory + (custom.takeIf { l -> l.any { it.id == BuiltInPresets.CUSTOM } }
            ?: (listOf(BuiltInPresets.customDefault) + custom))
        val settings = prefs.getString("settings", null)?.let { AppSettings.fromJson(JSONObject(it)) } ?: AppSettings()
        devicePresets = readMap("devicePresets").toMutableMap()
        trackOverrides = readMap("trackOverrides").toMutableMap()
        headphoneEqDirty = prefs.getBoolean("headphoneEqDirty", false)
        val mapping = readMap("genreMapping").ifEmpty { GenreClassifier.defaultMapping(presets) }

        _ui.value = UiState(presets = presets, settings = settings, genreMapping = mapping)
        outputs = OutputMonitor(ctx) { onOutputChanged(it) }
        val out = outputs.current()
        val id = devicePresetId(out)
        update { it.copy(output = out, selectedId = id, working = it.preset(id) ?: it.working) }
        refreshPermissions()
        outputs.start()
        applyAudio()
    }

    // ---------------------------------------------------------------- Presets

    private fun devicePresetId(o: OutputInfo = _ui.value.output): String =
        devicePresets[o.key]?.takeIf { id -> _ui.value.presets.any { it.id == id } } ?: BuiltInPresets.SONY_REFERENCE

    /** A user's pick. Saved for the current output device and, while auto-EQ is on and a song is playing, for that song. */
    fun selectPreset(id: String) {
        val u = _ui.value
        val p = u.preset(id) ?: return
        devicePresets[u.output.key] = id
        saveMap("devicePresets", devicePresets)
        val np = u.nowPlaying
        val remember = u.settings.autoEq && np != null
        if (remember) {
            trackOverrides[np!!.trackKey] = id
            if (trackOverrides.size > 500) trackOverrides.remove(trackOverrides.keys.first())
            saveMap("trackOverrides", trackOverrides)
        }
        update {
            it.copy(selectedId = id, working = p, autoChosen = false, trackOverride = remember,
                autoReason = if (remember) "Your pick for this song" else null)
        }
        applyAudio()
    }

    fun stepPreset(delta: Int) {
        val u = _ui.value
        val i = u.presets.indexOfFirst { it.id == u.selectedId }.coerceAtLeast(0)
        selectPreset(u.presets[(i + delta).mod(u.presets.size)].id)
    }

    fun forgetTrackOverride() {
        val np = _ui.value.nowPlaying ?: return
        if (trackOverrides.remove(np.trackKey) != null) saveMap("trackOverrides", trackOverrides)
        update { it.copy(trackOverride = false) }
        applyAutoEq(force = true)
    }

    /** Edits the working curve. Built-in presets are never changed: the edit lands in the Custom slot. */
    fun edit(transform: (EqPreset) -> EqPreset) {
        val u = _ui.value
        var base = u.working
        if (base.isBuiltIn) {
            base = base.copy(id = BuiltInPresets.CUSTOM, name = "Custom", isBuiltIn = false, notes = "Started from ${base.name}.")
            devicePresets[u.output.key] = base.id
            saveMap("devicePresets", devicePresets)
        }
        val edited = transform(base)
        update { s ->
            s.copy(working = edited, selectedId = edited.id, autoChosen = false, autoReason = null,
                presets = s.presets.map { if (it.id == edited.id) edited else it })
        }
        applyAudio()
        scheduleSavePresets()
    }

    fun saveAs(name: String) {
        val p = _ui.value.working.copyAs(name.trim().ifEmpty { "My preset" })
        update { it.copy(presets = it.presets + p) }
        scheduleSavePresets()
        selectPreset(p.id)
    }

    fun deletePreset(id: String) {
        val u = _ui.value
        val p = u.preset(id) ?: return
        if (p.isBuiltIn || p.id == BuiltInPresets.CUSTOM) return
        update { it.copy(presets = it.presets.filter { x -> x.id != id }) }
        scheduleSavePresets()
        if (u.selectedId == id) selectPreset(devicePresetId())
    }

    fun resetCurve() = edit { it.copy(graphicGains = List(10) { 0.0 }, preampDB = 0.0, clearBassDB = 0.0) }

    private fun scheduleSavePresets() {
        saveJob?.cancel()
        saveJob = scope.launch {
            delay(500)
            val arr = JSONArray()
            _ui.value.presets.filter { !it.isBuiltIn }.forEach { arr.put(it.toJson()) }
            prefs.edit().putString("customPresets", arr.toString()).apply()
        }
    }

    // ---------------------------------------------------------------- Settings

    fun updateSettings(f: (AppSettings) -> AppSettings) {
        val old = _ui.value.settings
        val new = f(old)
        if (new == old) return
        update { it.copy(settings = new) }
        prefs.edit().putString("settings", new.toJson().toString()).apply()
        if (old.autoEq != new.autoEq) {
            if (new.autoEq) applyAutoEq(force = true) else restoreDevicePreset()
        }
        if (!old.onlineGenreLookup && new.onlineGenreLookup) _ui.value.nowPlaying?.let { resolveGenre(it) }
        applyAudio()
        EqService.sync(ctx)
    }

    fun setGenreMapping(category: GenreCategory, presetId: String?) {
        val m = _ui.value.genreMapping.toMutableMap()
        if (presetId == null) m.remove(category.key) else m[category.key] = presetId
        update { it.copy(genreMapping = m) }
        saveMap("genreMapping", m)
        applyAutoEq(force = true)
    }

    fun retryGlobalEq() {
        phoneEq.retryGlobal(_ui.value.settings.scope)
        applyAudio()
    }

    // ---------------------------------------------------------------- Audio

    private fun applyAudio() {
        val u = _ui.value
        val s = u.settings
        if (s.engine == EqEngineKind.PHONE) {
            phoneEq.start(s.scope)
            phoneEq.apply(PhoneEq.params(u.working, s.eqEnabled, s.autoHeadroom, s.limiter))
            if (headphoneEqDirty) session?.let { hs ->
                if (hs.state.value.eqWritable) {
                    val o = originalHeadphoneEq()
                    if (o != null) hs.setEq(o.steps, o.presetId) else hs.setEq(HeadphoneEqMapping.FLAT)
                    setHeadphoneEqDirty(false)
                }
            }
        } else {
            phoneEq.stop()
            session?.let { hs ->
                if (hs.state.value.eqWritable) {
                    hs.setEq(if (s.eqEnabled) HeadphoneEqMapping.steps(u.working) else HeadphoneEqMapping.FLAT)
                    setHeadphoneEqDirty(true)
                }
            }
        }
        refreshEngineStatus()
    }

    private fun setHeadphoneEqDirty(v: Boolean) {
        if (headphoneEqDirty == v) return
        headphoneEqDirty = v
        prefs.edit().putBoolean("headphoneEqDirty", v).apply()
    }

    /** The user's own XM5 EQ, captured before this app ever wrote to it, so leaving onboard mode can put it back. */
    private fun originalHeadphoneEq(): local.xm5studio.headphones.HeadphoneEq? = runCatching {
        val o = JSONObject(prefs.getString("hpEqOriginal", null) ?: return null)
        val a = o.getJSONArray("steps")
        local.xm5studio.headphones.HeadphoneEq(o.getInt("preset"), List(a.length()) { a.getInt(it) })
    }.getOrNull()

    private fun captureOriginalHeadphoneEq(eq: local.xm5studio.headphones.HeadphoneEq?) {
        if (eq == null || headphoneEqDirty) return
        prefs.edit().putString("hpEqOriginal", JSONObject().put("preset", eq.presetId)
            .put("steps", JSONArray(eq.steps)).toString()).apply()
    }

    fun onAudioSessionOpened(id: Int, pkg: String) = phoneEq.onSessionOpened(id, pkg)
    fun onAudioSessionClosed(id: Int) = phoneEq.onSessionClosed(id)

    private fun refreshEngineStatus() {
        if (!::phoneEq.isInitialized) return
        val u = _ui.value
        val s = u.settings
        val st = when {
            s.engine == EqEngineKind.HEADPHONES -> {
                val hs = u.headphones
                when {
                    hs == null || !hs.ready -> EngineStatus("WAITING FOR XM5", "Headphone EQ applies once the XM5 control link is up.", EngineStatus.Level.IDLE)
                    !hs.eqWritable -> EngineStatus("HEADPHONE EQ N/A", "These headphones didn't report the XM5 EQ layout.", EngineStatus.Level.WARN)
                    hs.eqError != null -> EngineStatus("EQ NOT APPLIED", hs.eqError, EngineStatus.Level.WARN)
                    !s.eqEnabled -> EngineStatus("HEADPHONE EQ FLAT", "EQ is off; the XM5's onboard EQ is set flat.", EngineStatus.Level.IDLE)
                    else -> EngineStatus("HEADPHONE EQ ACTIVE", "Running on the XM5 itself. Uses no phone battery and works in every app.", EngineStatus.Level.OK)
                }
            }
            phoneEq.lostControl -> EngineStatus("EQ OVERRIDDEN", "Another equaliser app took over the audio effect. Close it, then tap Retry in Setup.", EngineStatus.Level.WARN)
            !s.eqEnabled -> EngineStatus("PROCESSING BYPASSED", "EQ is off. Nothing is processed.", EngineStatus.Level.IDLE)
            phoneEq.mode == PhoneEq.Mode.GLOBAL -> EngineStatus("SYSTEM-WIDE EQ ACTIVE", "Applied to all apps by Android's audio server.", EngineStatus.Level.OK)
            phoneEq.mode == PhoneEq.Mode.PER_APP && phoneEq.attachedSessions > 0 -> EngineStatus(
                "EQ ACTIVE · ${phoneEq.attachedSessions} APP${if (phoneEq.attachedSessions == 1) "" else "S"}",
                if (phoneEq.globalRefused) "This phone refused a system-wide effect, so the EQ attaches to each player that announces itself."
                else "Attached to players that announce their audio session (Spotify does).", EngineStatus.Level.OK)
            phoneEq.mode == PhoneEq.Mode.PER_APP -> EngineStatus("WAITING FOR A PLAYER",
                (if (phoneEq.globalRefused) "System-wide mode was refused (${phoneEq.lastError ?: "unknown"}). " else "") +
                    "Start playback in Spotify or Apple Music.", EngineStatus.Level.IDLE)
            else -> EngineStatus("ENGINE OFF", phoneEq.lastError ?: "", EngineStatus.Level.WARN)
        }
        if (st != u.engine) update { it.copy(engine = st) }
    }

    // ---------------------------------------------------------------- Output & headphones

    private fun onOutputChanged(o: OutputInfo) {
        val prev = _ui.value.output
        if (o == prev && _ui.value.presets.isNotEmpty() && session != null) return
        update { it.copy(output = o) }
        if (o.key != prev.key && !_ui.value.autoChosen) {
            val id = devicePresetId(o)
            _ui.value.preset(id)?.let { p -> update { it.copy(selectedId = id, working = p, autoReason = null, trackOverride = false) } }
            applyAudio()
        }
        if (o.kind == OutputInfo.Kind.BLUETOOTH && o.looksLikeSony) {
            if (session == null || session?.state?.value?.deviceName != o.name) connectHeadphones(auto = true)
        } else if (prev.kind == OutputInfo.Kind.BLUETOOTH && o.key != prev.key) {
            disconnectHeadphones()
        }
    }

    @SuppressLint("MissingPermission")
    private var autoRetried = false

    fun connectHeadphones(auto: Boolean = false) {
        if (!auto) autoRetried = false
        val out = _ui.value.output
        val btGranted = ContextCompat.checkSelfPermission(ctx, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
        if (!btGranted) {
            update { it.copy(headphones = HeadphoneSession.State(status = HeadphoneSession.Status.FAILED,
                message = "Allow Bluetooth access in Setup to control the headphones.", deviceName = out.name)) }
            return
        }
        val adapter = ctx.getSystemService(BluetoothManager::class.java)?.adapter ?: return
        val bonded = runCatching { adapter.bondedDevices.orEmpty() }.getOrDefault(emptySet())
        val dev = bonded.firstOrNull { it.name == out.name }
            ?: bonded.firstOrNull { it.name?.contains("1000XM5", true) == true }
            ?: run {
                update { it.copy(headphones = HeadphoneSession.State(status = HeadphoneSession.Status.FAILED,
                    message = "No paired WH-1000XM5 found. Pair it in Bluetooth settings first.")) }
                return
            }
        disconnectHeadphones()
        val hs = HeadphoneSession(RfcommTransport(dev, scope), scope, dev.name ?: "Headphones")
        hs.onReady = { captureOriginalHeadphoneEq(hs.state.value.eq); applyAudio() }
        hs.setBatteryPolling(uiVisible)
        session = hs
        sessionJob = scope.launch {
            var wasReady = false
            hs.state.collect { st ->
                update { it.copy(headphones = st) }
                if (st.ready && !wasReady) { hs.setBatteryPolling(uiVisible); autoRetried = false }
                wasReady = st.ready
                // One automatic retry: right after the XM5 connects, Sony's app may briefly hold the channel.
                if (auto && st.status == HeadphoneSession.Status.FAILED && !autoRetried) {
                    autoRetried = true
                    launch { delay(4000); if (session === hs) connectHeadphones(auto = true) }
                }
                refreshEngineStatus()
            }
        }
        hs.connect()
    }

    fun disconnectHeadphones() {
        sessionJob?.cancel(); sessionJob = null
        session?.disconnect()
        session = null
        update { it.copy(headphones = null) }
        refreshEngineStatus()
    }

    /** Sets the XM5's onboard EQ flat (phone engine), so it doesn't stack with the phone EQ. */
    fun flattenHeadphoneEq() {
        session?.takeIf { it.state.value.eqWritable }?.setEq(HeadphoneEqMapping.FLAT)
    }

    fun setNoiseMode(mode: NoiseMode) {
        val hs = session ?: return
        val n = hs.state.value.noise ?: return
        hs.applyNoise(n.copy(mode = mode))
    }

    fun setAmbientLevel(level: Int, changing: Boolean) {
        val hs = session ?: return
        val n = hs.state.value.noise ?: return
        hs.suppressNoiseNotifications = changing
        hs.applyNoise(n.copy(ambientLevel = level), changing)
    }

    fun setVoiceFocus(on: Boolean) {
        val hs = session ?: return
        val n = hs.state.value.noise ?: return
        hs.applyNoise(n.copy(voiceFocus = on))
    }

    // ---------------------------------------------------------------- Now playing & auto-EQ

    fun onNowPlaying(np: NowPlaying?) {
        if (!::ctx.isInitialized) return
        val prev = _ui.value.nowPlaying
        if (np == prev && np?.art === prev?.art) return
        update { it.copy(nowPlaying = np) }
        if (np == null) return
        if (prev?.trackKey != np.trackKey || _ui.value.genre?.trackKey != np.trackKey) resolveGenre(np)
    }

    private fun resolveGenre(np: NowPlaying) {
        resolveJob?.cancel()
        resolveJob = scope.launch {
            val settings = _ui.value.settings
            var raw = np.genre
            var source = if (raw.isNotBlank()) np.appName else ""
            if (raw.isBlank() && settings.onlineGenreLookup && np.artist.isNotBlank()) {
                update { it.copy(resolvingGenre = true) }
                delay(350)   // skip tracks the user is flicking past
                val found = lookup.lookup(np.artist, np.title)
                raw = found.orEmpty()
                source = if (found == null) "offline" else "Apple catalogue"
            }
            val cat = GenreClassifier.classify(raw, np.artist, np.albumArtist)
            update { it.copy(genre = GenreResult(np.trackKey, raw, cat, source), resolvingGenre = false) }
            applyAutoEq()
        }
    }

    private fun applyAutoEq(force: Boolean = false) {
        val u = _ui.value
        if (!u.settings.autoEq) return
        val np = u.nowPlaying ?: return
        val g = u.genre?.takeIf { it.trackKey == np.trackKey } ?: return
        val valid = { id: String? -> id != null && u.presets.any { it.id == id } }
        val override = trackOverrides[np.trackKey]?.takeIf(valid)
        val mapped = u.genreMapping[g.category.key]?.takeIf(valid)
        val (id, reason, isOverride) = when {
            override != null -> Triple(override, "Your pick for this song", true)
            mapped != null -> Triple(mapped, "${g.raw.ifBlank { "Artist" }} → ${g.category.displayName}", false)
            g.raw.isBlank() && g.source == "offline" -> Triple(null, "Offline · couldn't look up the genre", false)
            g.raw.isBlank() -> Triple(null, "No genre found · using device preset", false)
            else -> Triple(null, "“${g.raw}” isn't mapped · using device preset", false)
        }
        val target = id ?: devicePresetId()
        val p = u.preset(target) ?: return
        if (!force && target == u.selectedId && u.autoReason == reason) return
        update { it.copy(selectedId = target, working = p, autoChosen = id != null, autoReason = reason, trackOverride = isOverride) }
        applyAudio()
    }

    private fun restoreDevicePreset() {
        val id = devicePresetId()
        val p = _ui.value.preset(id) ?: return
        update { it.copy(selectedId = id, working = p, autoChosen = false, autoReason = null, trackOverride = false) }
        applyAudio()
    }

    // ---------------------------------------------------------------- Lifecycle & permissions

    fun setUiVisible(visible: Boolean) {
        uiVisible = visible
        session?.setBatteryPolling(visible)
        if (visible) { refreshPermissions(); outputs.refresh() }
    }

    fun refreshPermissions() {
        val notif = NotificationManagerCompat.getEnabledListenerPackages(ctx).contains(ctx.packageName)
        val bt = ContextCompat.checkSelfPermission(ctx, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
        val post = ContextCompat.checkSelfPermission(ctx, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        val p = Permissions(notif, bt, post)
        if (p != _ui.value.permissions) {
            val gainedBt = bt && !_ui.value.permissions.bluetooth
            update { it.copy(permissions = p) }
            if (gainedBt && _ui.value.output.looksLikeSony && session == null) connectHeadphones(auto = true)
        }
    }

    fun notificationAccessIntent(): Intent =
        Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
            .putExtra(Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                ComponentName(ctx, MediaListenerService::class.java).flattenToString())

    // ---------------------------------------------------------------- Persistence helpers

    private fun readArray(key: String): List<JSONObject> = runCatching {
        val a = JSONArray(prefs.getString(key, "[]")); List(a.length()) { a.getJSONObject(it) }
    }.getOrDefault(emptyList())

    private fun readMap(key: String): Map<String, String> = runCatching {
        val o = JSONObject(prefs.getString(key, "{}")!!); o.keys().asSequence().associateWith { o.getString(it) }
    }.getOrDefault(emptyMap())

    private fun saveMap(key: String, m: Map<String, String>) {
        prefs.edit().putString(key, JSONObject(m as Map<*, *>).toString()).apply()
    }
}
