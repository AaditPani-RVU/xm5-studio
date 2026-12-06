package local.xm5studio.headphones

// Sony "MDR" framing and V2 messages, ported from the Mac app (XM5Control).
//
//   0x3E | escape( type, seq, size[4, big-endian], payload…, checksum ) | 0x3C
//
// The protocol was reverse-engineered by the open-source SonyHeadphonesClient projects.

data class MdrPacket(val type: Int, val seq: Int, val payload: List<Int> = emptyList()) {
    val isAck get() = type == ACK

    companion object {
        const val ACK = 0x01
        const val DATA_MDR = 0x0C
        const val DATA_MDR_NO2 = 0x0E
    }
}

object MdrFraming {
    const val START = 0x3E
    const val END = 0x3C
    private const val ESC = 0x3D

    fun checksum(bytes: List<Int>): Int = bytes.sum() and 0xFF

    fun encode(p: MdrPacket): ByteArray {
        val n = p.payload.size
        val body = mutableListOf(p.type and 0xFF, p.seq and 0xFF, (n ushr 24) and 0xFF, (n ushr 16) and 0xFF, (n ushr 8) and 0xFF, n and 0xFF)
        body += p.payload.map { it and 0xFF }
        body += checksum(body)
        val out = ArrayList<Int>(body.size + 8)
        out += START
        for (b in body) when (b) {
            0x3C -> { out += ESC; out += 0x2C }
            0x3D -> { out += ESC; out += 0x2D }
            0x3E -> { out += ESC; out += 0x2E }
            else -> out += b
        }
        out += END
        return ByteArray(out.size) { out[it].toByte() }
    }

    /** Decodes the bytes between the markers; null when malformed. */
    fun decodeBody(escaped: List<Int>): MdrPacket? {
        val body = ArrayList<Int>(escaped.size)
        var i = 0
        while (i < escaped.size) {
            val b = escaped[i++]
            if (b == ESC) {
                if (i >= escaped.size) return null
                body += when (escaped[i++]) {
                    0x2C -> 0x3C
                    0x2D -> 0x3D
                    0x2E -> 0x3E
                    else -> return null
                }
            } else body += b
        }
        if (body.size < 7) return null
        if (checksum(body.subList(0, body.size - 1)) != body.last()) return null
        val size = (body[2] shl 24) or (body[3] shl 16) or (body[4] shl 8) or body[5]
        val payload = body.subList(6, body.size - 1).toList()
        if (payload.size != size) return null
        return MdrPacket(body[0], body[1], payload)
    }
}

/** Reassembles packets from an arbitrarily chunked byte stream. */
class MdrDeframer {
    private val buffer = ArrayList<Int>()
    var droppedFrames = 0
        private set

    fun reset() = buffer.clear()

    fun feed(bytes: ByteArray): List<MdrPacket> {
        bytes.forEach { buffer += it.toInt() and 0xFF }
        val packets = mutableListOf<MdrPacket>()
        while (true) {
            val start = buffer.indexOf(MdrFraming.START)
            if (start < 0) { buffer.clear(); break }
            if (start > 0) buffer.subList(0, start).clear()
            var stop = -1
            for (j in 1 until buffer.size) {
                if (buffer[j] == MdrFraming.END || buffer[j] == MdrFraming.START) { stop = j; break }
            }
            if (stop < 0) break
            if (buffer[stop] == MdrFraming.START) {
                droppedFrames++
                buffer.subList(0, stop).clear()
                continue
            }
            val p = MdrFraming.decodeBody(buffer.subList(1, stop).toList())
            if (p != null) packets += p else droppedFrames++
            buffer.subList(0, stop + 1).clear()
        }
        if (buffer.size > 1 shl 16) buffer.clear()
        return packets
    }
}

enum class NoiseMode { NOISE_CANCELLING, AMBIENT, OFF }

enum class NoiseVariant(val code: Int, val payloadLength: Int) {
    DUAL_SWITCH(0x17, 7),
    DUAL_SWITCH_ADAPTIVE(0x19, 9),
    AMBIENT_ONLY(0x22, 6);

    companion object { fun of(code: Int) = entries.firstOrNull { it.code == code } }
}

data class NoiseSettings(
    val mode: NoiseMode = NoiseMode.OFF,
    val ambientLevel: Int = 10,
    val voiceFocus: Boolean = false,
    internal val wireMode: Int = 0,
    internal val adaptiveFlag: Int = 0,
    internal val adaptiveSensitivity: Int = 0,
) {
    companion object { val LEVELS = 1..20 }
}

enum class Charging { NOT_CHARGING, CHARGING, CHARGED, UNKNOWN }

data class Battery(val percent: Int, val charging: Charging)

/** The onboard equaliser: a preset id and its band steps, centred (−10…+10). For the XM5: Clear Bass + 5 bands. */
data class HeadphoneEq(val presetId: Int, val steps: List<Int>)

sealed interface MdrMessage {
    data class ProtocolInfo(val version: Long) : MdrMessage
    data class Noise(val variant: NoiseVariant, val settings: NoiseSettings, val changing: Boolean) : MdrMessage
    data class Power(val battery: Battery) : MdrMessage
    data class Eq(val eq: HeadphoneEq, val isNotification: Boolean) : MdrMessage
    data class Other(val command: Int) : MdrMessage
}

object MdrCommand {
    private const val GET_PROTOCOL_INFO = 0x00
    private const val RET_PROTOCOL_INFO = 0x01
    private const val GET_CAPABILITY_INFO = 0x02
    private const val GET_SUPPORT_FUNCTION = 0x06
    private const val GET_POWER_STATUS = 0x22
    private const val RET_POWER_STATUS = 0x23
    private const val NTFY_POWER_STATUS = 0x25
    private const val GET_EQ_PARAM = 0x56
    private const val RET_EQ_PARAM = 0x57
    private const val SET_EQ_PARAM = 0x58
    private const val NTFY_EQ_PARAM = 0x59
    private const val GET_NOISE_PARAM = 0x66
    private const val RET_NOISE_PARAM = 0x67
    private const val SET_NOISE_PARAM = 0x68
    private const val NTFY_NOISE_PARAM = 0x69
    private const val EQ_TYPE_PRESET = 0x00

    /** Sony's "Custom" EQ slot. */
    const val EQ_PRESET_CUSTOM = 0xA0

    fun protocolInfoRequest() = listOf(GET_PROTOCOL_INFO, 0x00)
    fun capabilityRequest() = listOf(GET_CAPABILITY_INFO, 0x00)
    fun supportFunctionRequest() = listOf(GET_SUPPORT_FUNCTION, 0x00)
    fun batteryRequest() = listOf(GET_POWER_STATUS, 0x00)
    fun noiseControlRequest(v: NoiseVariant) = listOf(GET_NOISE_PARAM, v.code)
    fun eqRequest() = listOf(GET_EQ_PARAM, EQ_TYPE_PRESET)

    fun setEq(presetId: Int, steps: List<Int>): List<Int> =
        listOf(SET_EQ_PARAM, EQ_TYPE_PRESET, presetId and 0xFF, steps.size) + steps.map { (it + 10).coerceIn(0, 20) }

    fun setNoiseControl(s: NoiseSettings, v: NoiseVariant, changing: Boolean): List<Int> {
        val status = if (changing) 0x00 else 0x01
        val total = if (s.mode == NoiseMode.OFF) 0 else 1
        val level = s.ambientLevel.coerceIn(NoiseSettings.LEVELS)
        val voice = if (s.voiceFocus) 1 else 0
        val mode = when (s.mode) {
            NoiseMode.NOISE_CANCELLING -> 0
            NoiseMode.AMBIENT -> 1
            NoiseMode.OFF -> s.wireMode
        }
        val head = listOf(SET_NOISE_PARAM, v.code, status, total)
        return head + when (v) {
            NoiseVariant.DUAL_SWITCH -> listOf(mode, voice, level)
            NoiseVariant.DUAL_SWITCH_ADAPTIVE -> listOf(mode, voice, level, s.adaptiveFlag, s.adaptiveSensitivity)
            NoiseVariant.AMBIENT_ONLY -> listOf(voice, level)
        }
    }

    fun parse(p: List<Int>): MdrMessage? {
        val cmd = p.firstOrNull() ?: return null
        return when (cmd) {
            RET_PROTOCOL_INFO -> {
                if (p.size < 6) return null
                MdrMessage.ProtocolInfo((p[2].toLong() shl 24) or (p[3].toLong() shl 16) or (p[4].toLong() shl 8) or p[5].toLong())
            }
            RET_NOISE_PARAM, NTFY_NOISE_PARAM -> {
                if (p.size < 2) return null
                val v = NoiseVariant.of(p[1]) ?: return null
                if (p.size < v.payloadLength) return null
                val changing = p[2] == 0x00
                val total = p[3] != 0
                val s = when (v) {
                    NoiseVariant.DUAL_SWITCH, NoiseVariant.DUAL_SWITCH_ADAPTIVE -> NoiseSettings(
                        mode = if (!total) NoiseMode.OFF else if (p[4] == 0) NoiseMode.NOISE_CANCELLING else NoiseMode.AMBIENT,
                        ambientLevel = p[6].coerceIn(NoiseSettings.LEVELS),
                        voiceFocus = p[5] == 1,
                        wireMode = p[4],
                        adaptiveFlag = if (v == NoiseVariant.DUAL_SWITCH_ADAPTIVE) p[7] else 0,
                        adaptiveSensitivity = if (v == NoiseVariant.DUAL_SWITCH_ADAPTIVE) p[8] else 0,
                    )
                    NoiseVariant.AMBIENT_ONLY -> NoiseSettings(
                        mode = if (total) NoiseMode.AMBIENT else NoiseMode.OFF,
                        ambientLevel = p[5].coerceIn(NoiseSettings.LEVELS),
                        voiceFocus = p[4] == 1,
                        wireMode = 1,
                    )
                }
                MdrMessage.Noise(v, s, changing)
            }
            RET_POWER_STATUS, NTFY_POWER_STATUS -> {
                if (p.size < 4 || p[1] != 0x00) return MdrMessage.Other(cmd)
                val c = when (p[3]) { 0 -> Charging.NOT_CHARGING; 1 -> Charging.CHARGING; 3 -> Charging.CHARGED; else -> Charging.UNKNOWN }
                MdrMessage.Power(Battery(minOf(p[2], 100), c))
            }
            RET_EQ_PARAM, NTFY_EQ_PARAM -> {
                if (p.size < 4 || p[1] != EQ_TYPE_PRESET) return MdrMessage.Other(cmd)
                val n = p[3]
                if (n > 16 || p.size < 4 + n) return MdrMessage.Other(cmd)
                MdrMessage.Eq(HeadphoneEq(p[2], p.subList(4, 4 + n).map { it - 10 }), cmd == NTFY_EQ_PARAM)
            }
            else -> MdrMessage.Other(cmd)
        }
    }
}
