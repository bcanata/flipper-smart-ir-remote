package dev.canata.smartir.core

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.CRC32
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Referans: Flipper'in C kodlayicisi (android/tools/ir_referans/uret.sh). */
class IrEncoderTest {
    private val lines = javaClass.classLoader!!.getResource("flipper_referans.txt")!!.readText().lines()
        .filter { it.isNotBlank() }.map { it.split(' ') }

    @Test
    fun `every protocol matches Flipper timings`() {
        val samples = lines.filter { it[0] == "ornek" }
        assertEquals(IrEncoder.PROTOCOLS, samples.map { it[1] }.toSet())
        for (s in samples) {
            val p = IrEncoder.encode(s[1], s[2].toLong(16), s[3].toLong(16), s[4] == "1")
            assertNotNull(s[1], p)
            assertEquals(s[1], s[5].toInt(), p!!.frequency)
            assertArrayEquals(s.take(5).joinToString(" "), s.drop(6).map { it.toInt() }.toIntArray(), p.timings)
        }
    }

    @Test
    fun `every command of every bundled family matches Flipper`() {
        val dbs = TestDb.all.mapKeys { it.key.fileName }
        val families = lines.filter { it[0] == "aile" }
        assertEquals(dbs.values.sumOf { it.familyCount }, families.size)
        var n = 0
        for (l in families) {
            val (proto, address, commands) = dbs.getValue(l[1]).familyCommands(l[2].toInt())
            assertEquals(l[3], proto)
            assertEquals(l[4].toLong(16), address)
            assertEquals(l[5].toInt(), commands.size)
            val crc = CRC32()
            for (c in commands) {
                val t = IrEncoder.encode(proto, address, c)!!.timings
                val b = ByteBuffer.allocate(4 * (t.size + 1)).order(ByteOrder.LITTLE_ENDIAN).putInt(t.size)
                t.forEach { b.putInt(it) }
                crc.update(b.array())
                n++
            }
            assertEquals(l.joinToString(" "), l[6].toLong(16), crc.value)
        }
        assertTrue("$n", n > 20_000)
    }

    @Test
    fun `unknown protocol is refused`() = assertNull(IrEncoder.encode("Nope", 1, 2))
}

class PhonePatternTest {
    @Test
    fun `patterns fit the Android limits and long captures end at a frame gap`() {
        for (d in TestDb.all.values) for (s in d.allRawSignals()) {
            val p = IrEncoder.encode(s)!!
            val t = p.forPhone()
            assertEquals(0, t.size % 2)
            assertTrue(t.isNotEmpty() && t.all { it > 0 } && t.sumOf { it.toLong() } < 2_000_000)
            if (p.durationUs < 1_800_000) assertTrue(t.size >= p.timings.size)
            else assertTrue("${t.last()}", t.last() >= 8_000)
        }
        val nec = IrEncoder.encode("NEC", 4, 8)!!
        assertArrayEquals(nec.timings, nec.forPhone().copyOf(nec.timings.size))
    }
}
