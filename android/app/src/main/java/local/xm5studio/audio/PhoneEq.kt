package local.xm5studio.audio

import android.media.audiofx.DynamicsProcessing
import android.util.Log
import local.xm5studio.core.EffectScope
import local.xm5studio.core.EqPreset
import local.xm5studio.core.Response
import kotlin.math.sqrt

/**
 * System-wide EQ through Android's built-in DynamicsProcessing effect.
 *
 * Android has no equivalent of the macOS process tap, so instead of processing samples ourselves we
 * hand the curve to the platform effect, which runs inside the audio server. That is why the battery
 * cost is negligible: no audio passes through this app.
 *
 * GLOBAL attaches one effect to the output mix (session 0), which covers every app.
 * PER_APP attaches to each player's own session, announced by the player (Spotify does this).
 * If GLOBAL is refused by the device, we fall back to PER_APP automatically.
 */
class PhoneEq(private val onStatus: () -> Unit) {
    data class Params(val gainsDB: FloatArray, val preampDB: Float, val limiter: Boolean, val enabled: Boolean) {
        override fun equals(other: Any?) = other is Params && gainsDB.contentEquals(other.gainsDB) &&
            preampDB == other.preampDB && limiter == other.limiter && enabled == other.enabled
        override fun hashCode() = gainsDB.contentHashCode() * 31 + preampDB.hashCode()
    }

    enum class Mode { OFF, GLOBAL, PER_APP }

    var mode = Mode.OFF
        private set
    var globalRefused = false
        private set
    var lostControl = false
        private set
    var lastError: String? = null
        private set

    private var global: DynamicsProcessing? = null
    private val sessions = mutableMapOf<Int, DynamicsProcessing>()
    /** Sessions players have announced, kept even while in GLOBAL mode so a fallback can attach to them. */
    private val announced = mutableMapOf<Int, String>()
    private var params: Params? = null

    val attachedSessions: Int get() = sessions.size
    val announcedPackages: Collection<String> get() = announced.values

    companion object {
        private const val TAG = "PhoneEq"
        private const val PRIORITY = 1000

        /** ISO one-third-octave centres; each DynamicsProcessing band spans up to the midpoint with the next. */
        val CENTRES = doubleArrayOf(
            20.0, 25.0, 31.5, 40.0, 50.0, 63.0, 80.0, 100.0, 125.0, 160.0, 200.0, 250.0, 315.0, 400.0, 500.0,
            630.0, 800.0, 1000.0, 1250.0, 1600.0, 2000.0, 2500.0, 3150.0, 4000.0, 5000.0, 6300.0, 8000.0,
            10000.0, 12500.0, 16000.0, 20000.0,
        )
        private val CUTOFFS = FloatArray(CENTRES.size) { i ->
            if (i == CENTRES.lastIndex) 22000f else sqrt(CENTRES[i] * CENTRES[i + 1]).toFloat()
        }

        fun params(p: EqPreset, enabled: Boolean, autoHeadroom: Boolean, limiter: Boolean): Params {
            val c = Response.curve(p, CENTRES)
            return Params(
                gainsDB = FloatArray(c.size) { c[it].toFloat() },
                preampDB = Response.effectivePreamp(p, autoHeadroom).toFloat(),
                limiter = limiter,
                enabled = enabled,
            )
        }
    }

    fun start(scope: EffectScope) {
        val want = if (scope == EffectScope.GLOBAL && !globalRefused) Mode.GLOBAL else Mode.PER_APP
        if (mode == want) return
        releaseAll()
        mode = want
        if (mode == Mode.GLOBAL) {
            global = create(0)
            if (global == null) {
                globalRefused = true
                mode = Mode.PER_APP
            }
        }
        if (mode == Mode.PER_APP) announced.keys.toList().forEach { attachSession(it) }
        onStatus()
    }

    fun stop() {
        releaseAll()
        mode = Mode.OFF
        onStatus()
    }

    /** Retry GLOBAL after a refusal (e.g. the user closed another EQ app that held the output mix). */
    fun retryGlobal(scope: EffectScope) {
        globalRefused = false
        mode = Mode.OFF
        start(scope)
    }

    fun apply(p: Params) {
        if (p == params) return
        params = p
        global?.let { configure(it, p) }
        sessions.values.forEach { configure(it, p) }
        onStatus()
    }

    fun onSessionOpened(id: Int, pkg: String) {
        if (id <= 0) return
        announced[id] = pkg
        if (mode == Mode.PER_APP) attachSession(id)
        onStatus()
    }

    fun onSessionClosed(id: Int) {
        announced.remove(id)
        sessions.remove(id)?.let { runCatching { it.release() } }
        onStatus()
    }

    private fun attachSession(id: Int) {
        if (sessions.containsKey(id)) return
        create(id)?.let { sessions[id] = it }
    }

    private fun releaseAll() {
        global?.let { runCatching { it.release() } }
        global = null
        sessions.values.forEach { runCatching { it.release() } }
        sessions.clear()
        lostControl = false
    }

    private fun create(session: Int): DynamicsProcessing? {
        val p = params ?: Params(FloatArray(CENTRES.size), 0f, true, true)
        return try {
            val cfg = DynamicsProcessing.Config.Builder(
                DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                2,
                true, CENTRES.size,   // pre-EQ: the curve
                false, 1,             // multiband compressor: unused
                false, 1,             // post-EQ: unused
                true,                 // limiter
            )
                .setPreferredFrameDuration(10f)
                .setPreEqAllChannelsTo(eqOf(p))
                .setLimiterAllChannelsTo(limiterOf(p))
                .setInputGainAllChannelsTo(p.preampDB)
                .build()
            DynamicsProcessing(PRIORITY, session, cfg).also { dp ->
                dp.setControlStatusListener { _, hasControl ->
                    lostControl = !hasControl
                    onStatus()
                }
                dp.enabled = p.enabled
                lastError = null
                Log.i(TAG, "attached to session $session, control=${dp.hasControl()}")
            }
        } catch (t: Throwable) {
            lastError = t.message ?: t.javaClass.simpleName
            Log.w(TAG, "attach to session $session failed", t)
            null
        }
    }

    private fun eqOf(p: Params) = DynamicsProcessing.Eq(true, true, CENTRES.size).also { eq ->
        for (i in CENTRES.indices) eq.setBand(i, DynamicsProcessing.EqBand(true, CUTOFFS[i], p.gainsDB[i]))
    }

    private fun limiterOf(p: Params) =
        DynamicsProcessing.Limiter(true, p.limiter, 0, 1f, 60f, 10f, -1f, 0f)

    private fun configure(dp: DynamicsProcessing, p: Params) {
        try {
            dp.setPreEqAllChannelsTo(eqOf(p))
            dp.setLimiterAllChannelsTo(limiterOf(p))
            dp.setInputGainAllChannelsTo(p.preampDB)
            if (dp.enabled != p.enabled) dp.enabled = p.enabled
        } catch (t: Throwable) {
            lastError = t.message ?: t.javaClass.simpleName
            Log.w(TAG, "update failed", t)
        }
    }
}
