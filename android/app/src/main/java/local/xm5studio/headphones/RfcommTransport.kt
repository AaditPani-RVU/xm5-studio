package local.xm5studio.headphones

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothSocket
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException
import java.util.UUID

/** RFCOMM serial channel to Sony's control service. Blocking I/O runs on IO threads; callbacks on [main]. */
@SuppressLint("MissingPermission")   // callers check BLUETOOTH_CONNECT first; SecurityException is caught anyway
class RfcommTransport(
    private val device: BluetoothDevice,
    private val main: CoroutineScope,
) : MdrTransport {
    override var onOpen: (() -> Unit)? = null
    override var onData: ((ByteArray) -> Unit)? = null
    override var onClose: ((String) -> Unit)? = null

    @OptIn(ExperimentalCoroutinesApi::class)
    private val writer = Dispatchers.IO.limitedParallelism(1)
    @Volatile private var socket: BluetoothSocket? = null
    @Volatile private var closing = false
    private var readerJob: Job? = null

    companion object {
        /** Sony "MDR" V2 control service (WH-1000XM5 and other recent models). */
        val SERVICE_UUID: UUID = UUID.fromString("956C7B26-D49A-4BA8-B03F-B17D393CB6E2")
    }

    override fun open() {
        closing = false
        readerJob = main.launch {
            val s = withContext(Dispatchers.IO) {
                try {
                    device.createRfcommSocketToServiceRecord(SERVICE_UUID).also { it.connect() }
                } catch (e: SecurityException) {
                    null.also { main.launch { onClose?.invoke("Bluetooth permission is off. Allow it in Setup.") } }
                } catch (e: IOException) {
                    null.also {
                        if (!closing) main.launch {
                            onClose?.invoke("Couldn't open the headphones' control channel. Make sure they're on and connected, " +
                                "and close Sony's Headphones Connect app (only one app can control them at a time).")
                        }
                    }
                }
            } ?: return@launch
            if (closing) { runCatching { s.close() }; return@launch }
            socket = s
            onOpen?.invoke()
            val buf = ByteArray(1024)
            val input = s.inputStream
            while (true) {
                val n = withContext(Dispatchers.IO) { try { input.read(buf) } catch (e: IOException) { -1 } }
                if (n < 0) break
                if (n > 0) onData?.invoke(buf.copyOf(n))
            }
            socket = null
            if (!closing) onClose?.invoke("The headphones disconnected.")
        }
    }

    override fun close() {
        closing = true
        val s = socket
        socket = null
        if (s != null) main.launch(Dispatchers.IO) { runCatching { s.close() } }
    }

    override fun send(bytes: ByteArray) {
        val s = socket ?: return
        main.launch(writer) {
            try {
                s.outputStream.write(bytes); s.outputStream.flush()
            } catch (e: IOException) {
                if (!closing) withContext(Dispatchers.Main) { onClose?.invoke("Bluetooth write failed.") }
            }
        }
    }
}
