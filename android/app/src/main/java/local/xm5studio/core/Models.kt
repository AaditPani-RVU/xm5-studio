package local.xm5studio.core

import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale
import java.util.UUID

/** A 10-band graphic EQ preset with preamp and Clear Bass, as in XM5 Studio for Mac (graphic mode). */
data class EqPreset(
    val id: String,
    val name: String,
    val isBuiltIn: Boolean = false,
    val graphicGains: List<Double> = List(10) { 0.0 },
    val preampDB: Double = 0.0,
    val clearBassDB: Double = 0.0,
    val notes: String = "",
) {
    val isFlat: Boolean
        get() = preampDB == 0.0 && clearBassDB == 0.0 && graphicGains.all { it == 0.0 }

    fun copyAs(newName: String) =
        copy(id = UUID.randomUUID().toString().uppercase(Locale.US), name = newName, isBuiltIn = false)

    fun toJson(): JSONObject = JSONObject()
        .put("id", id)
        .put("name", name)
        .put("gains", JSONArray().also { a -> graphicGains.forEach { a.put(it) } })
        .put("preamp", preampDB)
        .put("clearBass", clearBassDB)
        .put("notes", notes)

    companion object {
        val FREQUENCIES = doubleArrayOf(32.0, 64.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0)
        val BAND_LABELS = listOf("32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k")
        const val GRAPHIC_Q = 1.41
        const val GAIN_MIN = -12.0
        const val GAIN_MAX = 12.0
        const val PREAMP_MIN = -18.0
        const val PREAMP_MAX = 6.0
        const val CLEAR_BASS_MIN = -10.0
        const val CLEAR_BASS_MAX = 10.0

        fun fromJson(o: JSONObject): EqPreset? = runCatching {
            val g = o.getJSONArray("gains")
            EqPreset(
                id = o.getString("id"),
                name = o.getString("name"),
                isBuiltIn = false,
                graphicGains = List(10) { i -> if (i < g.length()) g.getDouble(i) else 0.0 },
                preampDB = o.optDouble("preamp", 0.0),
                clearBassDB = o.optDouble("clearBass", 0.0),
                notes = o.optString("notes", ""),
            )
        }.getOrNull()
    }
}

object BuiltInPresets {
    /** Same identifiers as the Mac app, so presets line up across both. */
    fun uuid(n: Int): String = String.format(Locale.US, "5A3E0000-0000-4000-8000-%012d", n)

    val SONY_REFERENCE = uuid(1)
    val XM5_WARM_BASS = uuid(2)
    val CUSTOM = uuid(99)

    val factory: List<EqPreset> get() = BuiltInPresetData.all.filter { it.isBuiltIn }
    val customDefault: EqPreset get() = BuiltInPresetData.all.first { it.id == CUSTOM }
}

/** Where the EQ curve is applied. */
enum class EqEngineKind { PHONE, HEADPHONES }

/** Phone EQ attachment: one effect on the whole output mix, or one per player session. */
enum class EffectScope { GLOBAL, PER_APP }

data class AppSettings(
    val eqEnabled: Boolean = true,
    val autoEq: Boolean = true,
    val onlineGenreLookup: Boolean = true,
    val engine: EqEngineKind = EqEngineKind.PHONE,
    val scope: EffectScope = EffectScope.GLOBAL,
    val autoHeadroom: Boolean = true,
    val limiter: Boolean = true,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("eqEnabled", eqEnabled).put("autoEq", autoEq).put("onlineGenreLookup", onlineGenreLookup)
        .put("engine", engine.name).put("scope", scope.name)
        .put("autoHeadroom", autoHeadroom).put("limiter", limiter)

    companion object {
        fun fromJson(o: JSONObject): AppSettings {
            val d = AppSettings()
            return AppSettings(
                eqEnabled = o.optBoolean("eqEnabled", d.eqEnabled),
                autoEq = o.optBoolean("autoEq", d.autoEq),
                onlineGenreLookup = o.optBoolean("onlineGenreLookup", d.onlineGenreLookup),
                engine = runCatching { EqEngineKind.valueOf(o.getString("engine")) }.getOrDefault(d.engine),
                scope = runCatching { EffectScope.valueOf(o.getString("scope")) }.getOrDefault(d.scope),
                autoHeadroom = o.optBoolean("autoHeadroom", d.autoHeadroom),
                limiter = o.optBoolean("limiter", d.limiter),
            )
        }
    }
}
