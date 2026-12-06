package local.xm5studio.audio

import android.media.audiofx.Visualizer
import android.util.Log
import kotlin.math.hypot
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.pow

/**
 * Live spectrum of the phone's output mix through Android's Visualizer, for the Monitor display and the
 * headphone glow. Runs only while it's on screen: the caller starts it when shown and stops it when hidden.
 */
class LiveSpectrum(private val bands: Int = 28, private val onFrame: (FloatArray, FloatArray, Float) -> Unit) {
    private var viz: Visualizer? = null
    private val values = FloatArray(bands)
    private val peaks = FloatArray(bands)
    private val peakHold = IntArray(bands)
    var error: String? = null
        private set

    fun start(): Boolean {
        if (viz != null) return true
        return try {
            val v = Visualizer(0)
            v.enabled = false
            v.captureSize = Visualizer.getCaptureSizeRange()[1].coerceAtMost(1024)
            v.scalingMode = Visualizer.SCALING_MODE_NORMALIZED
            v.setDataCaptureListener(object : Visualizer.OnDataCaptureListener {
                override fun onWaveFormDataCapture(vis: Visualizer, waveform: ByteArray, samplingRate: Int) = Unit
                override fun onFftDataCapture(vis: Visualizer, fft: ByteArray, samplingRate: Int) = frame(fft, samplingRate / 1000.0)
            }, Visualizer.getMaxCaptureRate(), false, true)
            v.enabled = true
            viz = v
            error = null
            true
        } catch (t: Throwable) {
            error = t.message ?: t.javaClass.simpleName
            Log.w("LiveSpectrum", "visualizer unavailable", t)
            false
        }
    }

    fun stop() {
        viz?.let { runCatching { it.enabled = false; it.release() } }
        viz = null
        values.fill(0f); peaks.fill(0f)
        onFrame(values.copyOf(), peaks.copyOf(), 0f)
    }

    private fun frame(fft: ByteArray, fs: Double) {
        val n = fft.size / 2
        if (n < 4 || fs <= 0) return
        val binHz = fs / fft.size
        val lo = log10(32.0); val hi = log10(16000.0)
        var energy = 0f
        for (b in 0 until bands) {
            val f0 = 10.0.pow(lo + (hi - lo) * b / bands)
            val f1 = 10.0.pow(lo + (hi - lo) * (b + 1) / bands)
            val k0 = max(1, (f0 / binHz).toInt()); val k1 = max(k0 + 1, (f1 / binHz).toInt()).coerceAtMost(n - 1)
            var m = 0.0
            for (k in k0 until k1) m = max(m, hypot(fft[2 * k].toDouble(), fft[2 * k + 1].toDouble()))
            val db = 20 * log10(max(m, 1e-3) / 128.0)              // ≈ −60…0 dBFS
            val target = ((db + 60) / 60).toFloat().coerceIn(0f, 1f)
            // Ballistics: fast attack, smooth release.
            values[b] = if (target > values[b]) target else values[b] * 0.82f + target * 0.18f
            if (values[b] >= peaks[b]) { peaks[b] = values[b]; peakHold[b] = 12 }
            else if (peakHold[b] > 0) peakHold[b]-- else peaks[b] = max(0f, peaks[b] - 0.03f)
            energy += values[b]
        }
        onFrame(values.copyOf(), peaks.copyOf(), energy / bands)
    }
}
