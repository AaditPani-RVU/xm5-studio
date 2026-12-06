package local.xm5studio.audio

import android.content.Context
import android.media.AudioDeviceCallback
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Handler
import android.os.Looper

data class OutputInfo(val key: String, val name: String, val kind: Kind) {
    enum class Kind { BLUETOOTH, WIRED, USB, SPEAKER }

    val isXM5: Boolean get() = name.contains("1000XM5", ignoreCase = true)
    val looksLikeSony: Boolean
        get() = listOf("wh-1000", "wf-1000", "wh-ch", "wh-h", "wf-c", "linkbuds", "sony", "wh-xb", "wf-xb", "ult wear")
            .any { name.lowercase().contains(it) }

    val label: String
        get() = when (kind) {
            Kind.BLUETOOTH -> if (isXM5) "WH-1000XM5 · Bluetooth" else "$name · Bluetooth"
            Kind.WIRED -> "Wired headphones"
            Kind.USB -> "$name · USB"
            Kind.SPEAKER -> "Phone speaker"
        }

    companion object {
        val SPEAKER = OutputInfo("speaker", "Phone speaker", Kind.SPEAKER)
    }
}

/** Follows the media output (event-driven: no polling). Bluetooth wins over wired/USB, which win over the speaker. */
class OutputMonitor(context: Context, private val onChange: (OutputInfo) -> Unit) {
    private val am = context.getSystemService(AudioManager::class.java)
    private val callback = object : AudioDeviceCallback() {
        override fun onAudioDevicesAdded(added: Array<out AudioDeviceInfo>) = refresh()
        override fun onAudioDevicesRemoved(removed: Array<out AudioDeviceInfo>) = refresh()
    }

    fun start() {
        am.registerAudioDeviceCallback(callback, Handler(Looper.getMainLooper()))
        refresh()
    }

    fun refresh() = onChange(current())

    fun current(): OutputInfo {
        val devices = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        fun pick(vararg types: Int) = devices.firstOrNull { it.type in types }
        pick(AudioDeviceInfo.TYPE_BLUETOOTH_A2DP, AudioDeviceInfo.TYPE_BLE_HEADSET, AudioDeviceInfo.TYPE_BLE_SPEAKER)?.let {
            val n = it.productName?.toString().orEmpty().ifBlank { "Bluetooth audio" }
            return OutputInfo("bt:$n", n, OutputInfo.Kind.BLUETOOTH)
        }
        pick(AudioDeviceInfo.TYPE_WIRED_HEADPHONES, AudioDeviceInfo.TYPE_WIRED_HEADSET)?.let {
            return OutputInfo("wired", "Wired headphones", OutputInfo.Kind.WIRED)
        }
        pick(AudioDeviceInfo.TYPE_USB_HEADSET, AudioDeviceInfo.TYPE_USB_DEVICE)?.let {
            val n = it.productName?.toString().orEmpty().ifBlank { "USB audio" }
            return OutputInfo("usb:$n", n, OutputInfo.Kind.USB)
        }
        return OutputInfo.SPEAKER
    }
}
