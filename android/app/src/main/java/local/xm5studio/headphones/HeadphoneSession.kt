package local.xm5studio.headphones

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/** A byte pipe to the headphones. Callbacks arrive on the session's (main) scope. */
interface MdrTransport {
    var onOpen: (() -> Unit)?
    var onData: ((ByteArray) -> Unit)?
    var onClose: ((String) -> Unit)?
    fun open()
    fun close()
    fun send(bytes: ByteArray)
}

/**
 * One control connection to Sony headphones: framing, ACK/retry, the connect handshake, and state for
 * noise control, battery and the onboard EQ. Ported from the Mac HeadphoneSession. All calls on [scope]'s thread.
 *
 * Battery cost: nothing is polled in the background. The headphones push battery/noise/EQ changes as
 * notifications; battery is polled once a minute only while the app is on screen.
 */
class HeadphoneSession(
    private val transport: MdrTransport,
    private val scope: CoroutineScope,
    deviceName: String,
) {
    enum class Status { IDLE, CONNECTING, HANDSHAKING, READY, FAILED }

    data class State(
        val status: Status = Status.IDLE,
        val message: String? = null,
        val deviceName: String = "",
        val protocolVersion: Long? = null,
        val noise: NoiseSettings? = null,
        val noiseVariant: NoiseVariant? = null,
        val noiseUnsupported: Boolean = false,
        val battery: Battery? = null,
        val eq: HeadphoneEq? = null,
        val eqError: String? = null,
    ) {
        val ready get() = status == Status.READY
        val canControlNoise get() = ready && noiseVariant != null && noise != null
        /** The XM5 layout: Clear Bass + 5 bands. Other layouts are left alone rather than guessed at. */
        val eqWritable get() = ready && eq?.steps?.size == 6
    }

    private val _state = MutableStateFlow(State(deviceName = deviceName))
    val state: StateFlow<State> = _state.asStateFlow()
    private inline fun update(f: (State) -> State) {
        val old = _state.value
        val new = f(old)
        if (new.status != old.status || new.message != old.message) android.util.Log.i("XM5Session", "${new.status} ${new.message.orEmpty()}")
        _state.value = new
    }

    private enum class Tag { PLAIN, NOISE_SET, EQ_SET }
    private data class Outgoing(var payload: List<Int>, val tag: Tag = Tag.PLAIN)

    private val deframer = MdrDeframer()
    private var sendSeq = 0
    private val queue = ArrayDeque<Outgoing>()
    private var inflight: Outgoing? = null
    private var inflightAttempts = 0
    private var ackJob: Job? = null
    private var stepJob: Job? = null
    private var batteryJob: Job? = null
    private var noiseResyncJob: Job? = null
    private var eqVerifyJob: Job? = null
    private var probing = false
    private var probeIndex = 0
    private var lastLocalNoiseSet = 0L
    private var lastLocalEqSet = 0L
    private var awaitingEqVerify = false
    private var requestedEq: HeadphoneEq? = null

    /** Called whenever the onboard EQ becomes known (after connect), so the app can push its curve. */
    var onReady: (() -> Unit)? = null

    init {
        transport.onOpen = { transportOpened() }
        transport.onData = { received(it) }
        transport.onClose = { transportClosed(it) }
    }

    companion object {
        const val ACK_MS = 1000L
        const val MAX_RETRIES = 3
        const val PROTOCOL_INFO_MS = 4000L
        const val PROBE_MS = 1500L
        const val SETTLE_MS = 600L
        const val BATTERY_POLL_MS = 60_000L
        const val EQ_VERIFY_MS = 1200L
        const val NO_ANSWER = "Connected, but the headphones didn't answer. Close Sony's Headphones Connect app " +
            "(only one app can control them at a time), then tap Connect."
        private fun now() = System.currentTimeMillis()
    }

    // Lifecycle

    fun connect() {
        when (_state.value.status) {
            Status.CONNECTING, Status.HANDSHAKING, Status.READY -> return
            else -> Unit
        }
        resetSession()
        update { it.copy(status = Status.CONNECTING, message = null) }
        transport.open()
    }

    fun disconnect() {
        cancelTimers()
        queue.clear(); inflight = null
        val wasActive = _state.value.status != Status.IDLE
        update { State(deviceName = it.deviceName) }
        if (wasActive) transport.close()
    }

    private fun resetSession() {
        cancelTimers()
        queue.clear(); inflight = null; inflightAttempts = 0
        sendSeq = 0
        deframer.reset()
        probing = false; probeIndex = 0
        awaitingEqVerify = false; requestedEq = null
        update { State(deviceName = it.deviceName) }
    }

    private fun cancelTimers() {
        listOf(ackJob, stepJob, batteryJob, noiseResyncJob, eqVerifyJob).forEach { it?.cancel() }
        ackJob = null; stepJob = null; batteryJob = null; noiseResyncJob = null; eqVerifyJob = null
    }

    private fun fail(reason: String) {
        cancelTimers()
        queue.clear(); inflight = null
        update { it.copy(status = Status.FAILED, message = reason) }
        transport.close()
    }

    // Transport events

    private fun transportOpened() {
        if (_state.value.status != Status.CONNECTING) return
        update { it.copy(status = Status.HANDSHAKING) }
        enqueue(MdrCommand.protocolInfoRequest())
        stepJob = scope.launch {
            delay(PROTOCOL_INFO_MS)
            fail(NO_ANSWER)
        }
    }

    private fun transportClosed(reason: String) {
        val s = _state.value.status
        if (s == Status.IDLE || s == Status.FAILED) return
        cancelTimers()
        queue.clear(); inflight = null
        update { it.copy(status = Status.FAILED, message = reason) }
    }

    private fun received(bytes: ByteArray) {
        for (p in deframer.feed(bytes)) handle(p)
    }

    private fun handle(p: MdrPacket) {
        if (p.isAck) { handleAck(p.seq); return }
        // Everything else is acknowledged immediately, with the opposite sequence bit.
        transport.send(MdrFraming.encode(MdrPacket(MdrPacket.ACK, 1 - (p.seq and 1))))
        if (p.type != MdrPacket.DATA_MDR) return
        MdrCommand.parse(p.payload)?.let { handle(it) }
    }

    private fun handleAck(seq: Int) {
        if (inflight == null || seq != 1 - sendSeq) return
        sendSeq = seq
        ackJob?.cancel(); ackJob = null
        inflight = null; inflightAttempts = 0
        pump()
    }

    // Messages

    private fun handle(m: MdrMessage) {
        android.util.Log.d("XM5Session", "rx $m")
        val st = _state.value
        when (m) {
            is MdrMessage.ProtocolInfo -> {
                if (st.status != Status.HANDSHAKING || st.protocolVersion != null) return
                update { it.copy(protocolVersion = m.version) }
                stepJob?.cancel(); stepJob = null
                enqueue(MdrCommand.capabilityRequest())
                enqueue(MdrCommand.supportFunctionRequest())
                probing = true; probeIndex = 0
                probeNext()
            }
            is MdrMessage.Noise -> {
                if (probing) {
                    probing = false
                    stepJob?.cancel(); stepJob = null
                    update { it.copy(noiseVariant = m.variant, noise = m.settings) }
                    finishHandshake()
                    return
                }
                if (m.variant != st.noiseVariant || suppressNoiseNotifications) return
                if (hasPending(Tag.NOISE_SET) || now() - lastLocalNoiseSet < SETTLE_MS) return
                update { it.copy(noise = m.settings) }
            }
            is MdrMessage.Power -> update { it.copy(battery = m.battery) }
            is MdrMessage.Eq -> handleEq(m)
            is MdrMessage.Other -> Unit
        }
    }

    private fun handleEq(m: MdrMessage.Eq) {
        val firstRead = _state.value.eq == null
        if (awaitingEqVerify && !m.isNotification) {
            awaitingEqVerify = false
            val want = requestedEq
            val err = if (want != null && m.eq.steps != want.steps)
                "The headphones didn't take the EQ change (they report ${m.eq.steps.joinToString(" ")}). " +
                    "Check that Sony's app isn't also connected, and that the headphones' EQ isn't locked by another feature."
            else null
            update { it.copy(eq = m.eq, eqError = err) }
            return
        }
        if (!firstRead && (hasPending(Tag.EQ_SET) || now() - lastLocalEqSet < SETTLE_MS + EQ_VERIFY_MS)) return
        update { it.copy(eq = m.eq) }
        if (firstRead) onReady?.invoke()
    }

    private fun probeNext() {
        if (!probing) return
        val variants = NoiseVariant.entries
        if (probeIndex >= variants.size) {
            probing = false
            update { it.copy(noiseUnsupported = true) }
            finishHandshake()
            return
        }
        enqueue(MdrCommand.noiseControlRequest(variants[probeIndex]))
        stepJob?.cancel()
        stepJob = scope.launch {
            delay(PROBE_MS)
            probeIndex++
            probeNext()
        }
    }

    private fun finishHandshake() {
        if (_state.value.status != Status.HANDSHAKING) return
        update { it.copy(status = Status.READY, message = null) }
        enqueue(MdrCommand.batteryRequest())
        enqueue(MdrCommand.eqRequest())
        setBatteryPolling(pollBattery)
    }

    // Battery

    private var pollBattery = false

    /** Poll battery once a minute only while someone is looking at it. */
    fun setBatteryPolling(on: Boolean) {
        pollBattery = on
        batteryJob?.cancel(); batteryJob = null
        if (!on || _state.value.status != Status.READY) return
        batteryJob = scope.launch {
            while (isActive) {
                enqueue(MdrCommand.batteryRequest())
                delay(BATTERY_POLL_MS)
            }
        }
    }

    // Noise control

    var suppressNoiseNotifications = false

    fun applyNoise(settings: NoiseSettings, changing: Boolean = false) {
        val st = _state.value
        val variant = st.noiseVariant ?: return
        if (!st.canControlNoise) return
        var s = settings.copy(ambientLevel = settings.ambientLevel.coerceIn(NoiseSettings.LEVELS))
        s = when (s.mode) {
            NoiseMode.NOISE_CANCELLING -> s.copy(wireMode = 0)
            NoiseMode.AMBIENT -> s.copy(wireMode = 1)
            NoiseMode.OFF -> s
        }
        if (variant == NoiseVariant.AMBIENT_ONLY && s.mode == NoiseMode.NOISE_CANCELLING) s = s.copy(mode = NoiseMode.OFF)
        update { it.copy(noise = s) }
        lastLocalNoiseSet = now()
        enqueue(MdrCommand.setNoiseControl(s, variant, changing), Tag.NOISE_SET)
        noiseResyncJob?.cancel()
        noiseResyncJob = scope.launch {
            delay(SETTLE_MS + 300)
            if (_state.value.ready) enqueue(MdrCommand.noiseControlRequest(variant))
        }
    }

    // Onboard EQ

    /** Writes Clear Bass + band steps (−10…10) to the headphones' Custom EQ slot, then reads them back to verify. */
    fun setEq(steps: List<Int>, presetId: Int? = null) {
        val st = _state.value
        val cur = st.eq ?: return
        if (!st.eqWritable || steps.size != cur.steps.size) return
        val preset = presetId ?: if (cur.presetId in 0xA0..0xA5) cur.presetId else MdrCommand.EQ_PRESET_CUSTOM
        val want = HeadphoneEq(preset, steps.map { it.coerceIn(-10, 10) })
        if (want == cur && requestedEq == want) return
        requestedEq = want
        update { it.copy(eq = want) }
        lastLocalEqSet = now()
        enqueue(MdrCommand.setEq(want.presetId, want.steps), Tag.EQ_SET)
        eqVerifyJob?.cancel()
        eqVerifyJob = scope.launch {
            delay(EQ_VERIFY_MS)
            if (_state.value.ready) {
                awaitingEqVerify = true
                enqueue(MdrCommand.eqRequest())
            }
        }
    }

    // Outgoing queue

    private fun hasPending(tag: Tag) = inflight?.tag == tag || queue.any { it.tag == tag }

    private fun enqueue(payload: List<Int>, tag: Tag = Tag.PLAIN) {
        val existing = if (tag != Tag.PLAIN) queue.lastOrNull { it.tag == tag } else null
        if (existing != null) existing.payload = payload   // latest wins; never flood during a drag
        else queue.addLast(Outgoing(payload, tag))
        pump()
    }

    private fun pump() {
        if (inflight != null || queue.isEmpty()) return
        val s = _state.value.status
        if (s != Status.HANDSHAKING && s != Status.READY) return
        inflight = queue.removeFirst()
        inflightAttempts = 0
        transmitInflight()
    }

    private fun transmitInflight() {
        val out = inflight ?: return
        transport.send(MdrFraming.encode(MdrPacket(MdrPacket.DATA_MDR, sendSeq, out.payload)))
        inflightAttempts++
        val attempt = inflightAttempts
        ackJob?.cancel()
        ackJob = scope.launch {
            delay(ACK_MS)
            if (inflight == null || inflightAttempts != attempt) return@launch
            if (attempt > MAX_RETRIES) {
                fail(if (_state.value.status == Status.HANDSHAKING) NO_ANSWER else "The headphones stopped responding.")
            } else transmitInflight()
        }
    }
}
