package local.xm5studio.core

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.sqrt

enum class FilterType { PEAKING, LOW_SHELF, HIGH_SHELF, HIGH_PASS }

data class FilterSpec(
    val type: FilterType,
    val enabled: Boolean,
    val frequency: Double,
    val gainDB: Double = 0.0,
    val q: Double = 0.707,
)

/** RBJ "Audio EQ Cookbook" biquad, ported from the Mac app. Used here to *describe* the curve. */
class Biquad private constructor(
    private val b0: Double, private val b1: Double, private val b2: Double,
    private val a1: Double, private val a2: Double,
) {
    fun magnitudeDB(f: Double, fs: Double): Double {
        val w = 2 * PI * f / fs
        val c1 = cos(w); val s1 = sin(w); val c2 = cos(2 * w); val s2 = sin(2 * w)
        val nr = b0 + b1 * c1 + b2 * c2; val ni = -(b1 * s1 + b2 * s2)
        val dr = 1 + a1 * c1 + a2 * c2; val di = -(a1 * s1 + a2 * s2)
        val den = dr * dr + di * di
        if (den <= 0) return -240.0
        return 20 * log10(max(sqrt((nr * nr + ni * ni) / den), 1e-12))
    }

    companion object {
        fun design(s: FilterSpec, fs: Double): Biquad {
            val f = min(max(s.frequency, 10.0), fs * 0.49)
            val q = min(max(s.q, 0.1), 30.0)
            val g = min(max(s.gainDB, -30.0), 30.0)
            val w0 = 2 * PI * f / fs
            val cosw = cos(w0); val sinw = sin(w0)
            val alpha = sinw / (2 * q)
            val a = 10.0.pow(g / 40)
            var b0: Double; var b1: Double; var b2: Double; var a0: Double; var a1: Double; var a2: Double
            when (s.type) {
                FilterType.PEAKING -> {
                    b0 = 1 + alpha * a; b1 = -2 * cosw; b2 = 1 - alpha * a
                    a0 = 1 + alpha / a; a1 = -2 * cosw; a2 = 1 - alpha / a
                }
                FilterType.LOW_SHELF -> {
                    val k = 2 * sqrt(a) * alpha
                    b0 = a * ((a + 1) - (a - 1) * cosw + k)
                    b1 = 2 * a * ((a - 1) - (a + 1) * cosw)
                    b2 = a * ((a + 1) - (a - 1) * cosw - k)
                    a0 = (a + 1) + (a - 1) * cosw + k
                    a1 = -2 * ((a - 1) + (a + 1) * cosw)
                    a2 = (a + 1) + (a - 1) * cosw - k
                }
                FilterType.HIGH_SHELF -> {
                    val k = 2 * sqrt(a) * alpha
                    b0 = a * ((a + 1) + (a - 1) * cosw + k)
                    b1 = -2 * a * ((a - 1) + (a + 1) * cosw)
                    b2 = a * ((a + 1) + (a - 1) * cosw - k)
                    a0 = (a + 1) - (a - 1) * cosw + k
                    a1 = 2 * ((a - 1) - (a + 1) * cosw)
                    a2 = (a + 1) - (a - 1) * cosw - k
                }
                FilterType.HIGH_PASS -> {
                    b0 = (1 + cosw) / 2; b1 = -(1 + cosw); b2 = (1 + cosw) / 2
                    a0 = 1 + alpha; a1 = -2 * cosw; a2 = 1 - alpha
                }
            }
            return Biquad(b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)
        }
    }
}

/** The preset → curve translation shared by the phone EQ, the headphone EQ and the UI. */
object Response {
    const val SAMPLE_RATE = 48_000.0
    private const val CLEAR_BASS_FREQ = 105.0
    private const val CLEAR_BASS_Q = 0.65
    private const val SUBSONIC_FREQ = 18.0

    /** Same filter layout as the Mac DSPCompiler (graphic mode). */
    fun filters(p: EqPreset): List<FilterSpec> = buildList {
        add(FilterSpec(FilterType.HIGH_PASS, p.clearBassDB > 0.05, SUBSONIC_FREQ, q = 0.6))
        add(FilterSpec(FilterType.LOW_SHELF, abs(p.clearBassDB) > 0.01, CLEAR_BASS_FREQ, p.clearBassDB, CLEAR_BASS_Q))
        EqPreset.FREQUENCIES.forEachIndexed { i, f ->
            val g = p.graphicGains.getOrElse(i) { 0.0 }
            add(FilterSpec(FilterType.PEAKING, abs(g) > 0.001, f, g, EqPreset.GRAPHIC_Q))
        }
    }

    /** Curve in dB (excluding preamp) at each frequency. */
    fun curve(p: EqPreset, freqs: DoubleArray): DoubleArray {
        val bq = filters(p).filter { it.enabled }.map { Biquad.design(it, SAMPLE_RATE) }
        return DoubleArray(freqs.size) { i -> bq.sumOf { it.magnitudeDB(freqs[i], SAMPLE_RATE) } }
    }

    fun at(p: EqPreset, f: Double): Double = curve(p, doubleArrayOf(f))[0]

    fun logFrequencies(n: Int, lo: Double = 20.0, hi: Double = 20_000.0): DoubleArray {
        val l = log10(lo); val h = log10(hi)
        return DoubleArray(n) { 10.0.pow(l + (h - l) * it / (n - 1)) }
    }

    private val headroomFreqs = logFrequencies(256, 10.0, 22_000.0)

    fun maxGainDB(p: EqPreset): Double = curve(p, headroomFreqs).maxOrNull() ?: 0.0

    /** Preamp actually applied: the user's preamp minus the curve's peak boost when auto headroom is on. */
    fun effectivePreamp(p: EqPreset, autoHeadroom: Boolean): Double =
        if (!autoHeadroom) p.preampDB else p.preampDB - max(0.0, maxGainDB(p))
}

/**
 * The WH-1000XM5's onboard equaliser: Clear Bass plus five bands, each −10…+10 in 1 dB steps.
 * A 10-band preset is approximated by sampling its curve at the headphone's band centres.
 */
object HeadphoneEqMapping {
    val BAND_FREQS = doubleArrayOf(400.0, 1000.0, 2500.0, 6300.0, 16000.0)
    val LABELS = listOf("CLEAR BASS", "400", "1k", "2.5k", "6.3k", "16k")
    val FLAT: List<Int> = List(6) { 0 }

    /** [clearBass, 400 Hz, 1 kHz, 2.5 kHz, 6.3 kHz, 16 kHz] in steps of −10…10. */
    fun steps(p: EqPreset): List<Int> {
        val c = Response.curve(p, doubleArrayOf(50.0, 80.0, 125.0) + BAND_FREQS)
        val bands = (0 until 5).map { c[3 + it] }
        val low = (c[0] + c[1] + c[2]) / 3
        val clearBass = low - bands[0]
        return (listOf(clearBass) + bands).map { it.roundToInt().coerceIn(-10, 10) }
    }
}
