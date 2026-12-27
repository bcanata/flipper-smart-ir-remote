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
    private fun joined(c: List<PhoneChunk>) = c.flatMap { it.timings.dropLast(1) + (it.timings.last() + it.gapUs) }

    @Test
    fun `patterns fit the phone limits and keep the original timings`() {
        val raw = TestDb.all.values.flatMap { it.allRawSignals() }
        val long = sortedMapOf<String, Int>()
        var split = 0
        var tooLong = 0
        for (s in raw) {
            val p = IrEncoder.encode(s)!!
            val c = p.forPhone()
            assertTrue(c.isNotEmpty() && c.all { it.timings.size % 2 == 0 && it.timings.all { t -> t > 0 } })
            if (c.any { it.timings.sum() > 200_000 }) {
                tooLong++
                long.merge(TestDb.all.entries.first { s in it.value.allRawSignals() }.key.id, 1, Int::plus)
            }
            val j = joined(c)
            assertTrue(j.sumOf { it.toLong() } < 1_900_000)
            val n = minOf(j.size, p.timings.size)
            assertEquals(p.timings.take(n), j.take(n))
            if (p.durationUs < 1_800_000) assertTrue(j.size >= p.timings.size)
            if (c.size > 1) split++
        }
        assertTrue("$split", split > 400)
        assertEquals("$long", 8, tooLong) // araliksiz 200 ms suren vantilator/isitici kayitlari
    }

    @Test
    fun `minimum frame counts match the Flipper`() {
        fun frames(protocol: String) = IrEncoder.encode(protocol, 1, 2)!!.timings.toList().chunked(2).count { it.size < 2 || it[1] >= 10_000 }
        assertEquals(3, frames("SIRC")); assertEquals(3, frames("SIRC15")); assertEquals(3, frames("SIRC20"))
        assertEquals(2, frames("Pioneer")); assertEquals(1, frames("NEC")); assertEquals(1, frames("Samsung32"))
    }
}
