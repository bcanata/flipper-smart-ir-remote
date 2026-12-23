package dev.canata.smartir.core

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ProtocolTest {
    private fun hex(s: String) = s.split(' ').map { it.toInt(16).toByte() }.toByteArray()

    @Test
    fun `crc8 check value`() = assertEquals(0xF4, Codec.crc8("123456789".toByteArray(), 0, 9))

    @Test
    fun `send frame layout`() {
        val p = Codec.send(IrSignal.Parsed("NEC", 4, 0xFFFFFFFF))
        assertArrayEquals(hex("03 4E 45 43 04 00 00 00 FF FF FF FF"), p)
        val f = Codec.encode(Msg.SEND, 7, p)
        assertArrayEquals(hex("A5 02 07 0C 00"), f.copyOf(5))
        assertEquals(p.size + 6, f.size)
    }

    @Test
    fun `decoder handles split, joined and corrupt input`() {
        val a = Codec.encode(Msg.RESULT, 1, byteArrayOf(2, 0))
        val b = Codec.encode(Msg.IR_EVENT, 0, ByteArray(Codec.MAX_PAYLOAD) { it.toByte() })
        val broken = a.copyOf().also { it[5] = 9 }
        val stream = byteArrayOf(1, 2, 3) + broken + a + b + a
        for (chunk in listOf(1, 7, 20, 243, stream.size)) {
            val d = Codec.Decoder()
            val got = stream.toList().chunked(chunk).flatMap { d.feed(it.toByteArray()) }
            assertEquals("$chunk", listOf(Msg.RESULT, Msg.IR_EVENT, Msg.RESULT), got.map { it.type })
            assertEquals(Codec.MAX_PAYLOAD, got[1].payload.size)
        }
    }

    @Test
    fun `raw signal is split into chunks the Flipper accepts`() {
        val s = IrSignal.Raw(38000, 0.33f, List(500) { 100 + it })
        val parts = Codec.sendRaw(s)
        assertEquals(3, parts.size)
        var next = 0
        for (p in parts) {
            val r = Reader(p)
            assertEquals(38000L, r.u32()); assertEquals(33, r.u8()); assertEquals(500, r.u16())
            assertEquals(next, r.u16())
            while (r.remaining > 0) assertEquals(100 + next++, r.u16())
            assert(p.size <= Codec.MAX_PAYLOAD)
        }
        assertEquals(500, next)
    }

    @Test
    fun `hello request and v3 replies`() {
        val token = ByteArray(16) { (it + 1).toByte() }
        val q = Codec.hello("Android", token)
        assertEquals(1 + 7 + 16, q.size)
        assertArrayEquals(token, q.copyOfRange(8, 24))
        assertArrayEquals(ByteArray(16), Codec.hello("Android", null).copyOfRange(8, 24))

        val head = hex("03 E0 01 04 30 2E 31 32 03 41 62 63") // v3, 480, "0.12", "Abc"
        assertEquals(HelloInfo.Approval.PENDING, HelloInfo.parse(head + 0)!!.approval)
        assertEquals(HelloInfo.Approval.DENIED, HelloInfo.parse(head + 2)!!.approval)
        val ok = HelloInfo.parse(head + 1 + token)!!
        assertEquals("0.12", ok.appVersion); assertEquals("Abc", ok.deviceName)
        assertArrayEquals(token, ok.newToken)
        assertNull(HelloInfo.parse(head + 1)!!.newToken)
        assertNull(HelloInfo.parse(ByteArray(2)))
    }

    @Test
    fun `ir events`() {
        assertEquals(IrEvent(IrSignal.Parsed("NEC", 4, 8), 0), IrEvent.parse(hex("01 03 4E 45 43 04 00 00 00 08 00 00 00")))
        assertEquals(IrEvent(null, 300), IrEvent.parse(hex("00 2C 01")))
    }
}
