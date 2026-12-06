package local.xm5studio

import local.xm5studio.core.BuiltInPresetData
import local.xm5studio.core.BuiltInPresets
import local.xm5studio.core.GenreCategory
import local.xm5studio.core.GenreClassifier
import local.xm5studio.core.HeadphoneEqMapping
import local.xm5studio.core.Response
import local.xm5studio.headphones.HeadphoneEq
import local.xm5studio.headphones.MdrCommand
import local.xm5studio.headphones.MdrDeframer
import local.xm5studio.headphones.MdrFraming
import local.xm5studio.headphones.MdrMessage
import local.xm5studio.headphones.MdrPacket
import local.xm5studio.headphones.NoiseMode
import local.xm5studio.headphones.NoiseVariant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class CoreTest {
    @Test fun presetsMatchMac() {
        assertEquals(49, BuiltInPresetData.all.size)
        assertEquals("Sony Reference", BuiltInPresetData.all.first().name)
        assertEquals("5A3E0000-0000-4000-8000-000000000099", BuiltInPresets.CUSTOM)
        // Every category's default preset exists.
        val names = BuiltInPresetData.all.map { it.name }.toSet()
        GenreCategory.entries.forEach { c -> c.defaultPresetName?.let { assertTrue(it, it in names) } }
    }

    @Test fun genreClassification() {
        assertEquals(GenreCategory.PUNK, GenreClassifier.classify("Pop Punk"))
        assertEquals(GenreCategory.REGGAE, GenreClassifier.classify("Dancehall"))
        assertEquals(GenreCategory.LATIN, GenreClassifier.classify("Reggaeton"))
        assertEquals(GenreCategory.HIP_HOP, GenreClassifier.classify("Hip-Hop/Rap"))
        assertEquals(GenreCategory.OTHER, GenreClassifier.classify("Therapy"))
        assertEquals(GenreCategory.RNB, GenreClassifier.classify("R&B/Soul"))
        assertEquals(GenreCategory.HOUSE, GenreClassifier.classify("House"))
        assertEquals(GenreCategory.EDM, GenreClassifier.classify("Big Room"))
        assertEquals(GenreCategory.SHOEGAZE, GenreClassifier.classify("Alternative", "Slowdive"))
        assertEquals(GenreCategory.SHOEGAZE, GenreClassifier.classify("Alternative", "Slowdive, Someone Else"))
        assertEquals(GenreCategory.POST_PUNK, GenreClassifier.classify("Alternative", "Cure"))
        assertEquals(GenreCategory.INDIAN, GenreClassifier.classify("Bollywood"))
    }

    @Test fun headroomAndCurve() {
        val flat = BuiltInPresetData.all.first()
        assertEquals(0.0, Response.maxGainDB(flat), 1e-6)
        val bass = BuiltInPresetData.all.first { it.name == "Extra Bass" }
        assertTrue(Response.maxGainDB(bass) > 6)
        assertTrue(Response.effectivePreamp(bass, true) < -6)
        assertTrue(abs(Response.at(bass, 32.0)) > 4)
    }

    @Test fun headphoneMapping() {
        assertEquals(HeadphoneEqMapping.FLAT, HeadphoneEqMapping.steps(BuiltInPresetData.all.first()))
        val vocal = HeadphoneEqMapping.steps(BuiltInPresetData.all.first { it.name == "Vocal Clarity" })
        assertTrue(vocal[0] < 0)   // less Clear Bass
        assertTrue(vocal[2] > 0)   // 1 kHz up
        BuiltInPresetData.all.forEach { p -> HeadphoneEqMapping.steps(p).forEach { assertTrue(it in -10..10) } }
    }

    @Test fun framingRoundTripWithEscapes() {
        val p = MdrPacket(MdrPacket.DATA_MDR, 1, listOf(0x3C, 0x3D, 0x3E, 0x00, 0xFF))
        val bytes = MdrFraming.encode(p)
        val d = MdrDeframer()
        // Feed one byte at a time, as RFCOMM may.
        val out = bytes.flatMap { d.feed(byteArrayOf(it)) }
        assertEquals(listOf(p), out)
        assertEquals(0, d.droppedFrames)
    }

    @Test fun capturedAckFrame() {
        // ACK with seq 1 as sent by real Sony devices.
        val ack = MdrFraming.encode(MdrPacket(MdrPacket.ACK, 1))
        assertEquals(listOf(0x3E, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x02, 0x3C), ack.map { it.toInt() and 0xFF })
    }

    @Test fun noiseRoundTrip() {
        val m = MdrCommand.parse(listOf(0x67, 0x17, 0x01, 0x01, 0x01, 0x01, 0x0C)) as MdrMessage.Noise
        assertEquals(NoiseVariant.DUAL_SWITCH, m.variant)
        assertEquals(NoiseMode.AMBIENT, m.settings.mode)
        assertEquals(12, m.settings.ambientLevel)
        assertEquals(true, m.settings.voiceFocus)
        assertEquals(listOf(0x68, 0x17, 0x01, 0x01, 0x01, 0x01, 0x0C), MdrCommand.setNoiseControl(m.settings, m.variant, false))
    }

    @Test fun eqParseAndSet() {
        val m = MdrCommand.parse(listOf(0x57, 0x00, 0xA0, 0x06, 10, 12, 8, 10, 15, 20)) as MdrMessage.Eq
        assertEquals(HeadphoneEq(0xA0, listOf(0, 2, -2, 0, 5, 10)), m.eq)
        assertEquals(listOf(0x58, 0x00, 0xA0, 0x06, 10, 12, 8, 10, 15, 20), MdrCommand.setEq(0xA0, m.eq.steps))
    }
}
