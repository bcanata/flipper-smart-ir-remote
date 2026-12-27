package dev.canata.smartir.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class IrDatabaseTest {
    @Test
    fun `all categories open and every code yields a remote`() {
        for ((c, d) in TestDb.all) {
            assertTrue(c.id, d.brands.size > 50)
            assertEquals(c.id, d.brands.map { it.name.lowercase() }.sorted(), d.brands.map { it.name.lowercase() })
            for (k in TestKey.entries) {
                val list = d.scanList(k)
                assertTrue("${c.id} $k", list.isNotEmpty())
                for (code in list) {
                    assertNotNull(d.testSignal(code, k))
                    assertTrue(d.remote(code).buttons.isNotEmpty())
                }
            }
            for (b in d.brands) {
                assertEquals(b.name, b.codeCount, d.codes(b).size)
                d.codes(b).forEach { d.remote(it) }
            }
        }
    }

    @Test
    fun `known TV brands`() {
        fun first(name: String): IrSignal? {
            val b = TestDb.tv.brands.first { it.name == name }
            return TestDb.tv.testSignal(TestDb.tv.codes(b).first(), TestKey.POWER)
        }
        assertEquals(IrSignal.Parsed("Samsung32", 7, 2), first("Samsung"))
        (first("LG") as IrSignal.Parsed).let { assertEquals("NEC" to 4L, it.protocol to it.address) }
        (first("Sony") as IrSignal.Parsed).let { assertEquals("SIRC" to 1L, it.protocol to it.address) }
    }

    @Test
    fun `remote and ir file`() {
        val d = TestDb.tv
        val r = d.remote(d.scanList(TestKey.POWER).first())
        assertEquals(IrSignal.Parsed("RC5", 1, 0x0C), r.buttons.first { it.name == "Power" }.signal)
        val text = IrFile.text(r)
        assertTrue(text.startsWith("Filetype: IR signals file\nVersion: 1\n"))
        assertTrue("name: Power\ntype: parsed\nprotocol: RC5\naddress: 01 00 00 00\ncommand: 0C 00 00 00\n" in text)
        assertEquals("GrundigTV2024", IrFile.safeName("Grundig TV/2024 ü"))
    }

    @Test
    fun `raw signals are usable`() {
        for ((c, d) in TestDb.all) for (s in d.allRawSignals()) {
            assertTrue(c.id, s.frequency in 30_000..60_000)
            assertTrue(c.id, s.timings.size >= 4)
        }
    }

    @Test
    fun `identify lookup`() {
        assertNotNull(TestDb.tv.family("NEC", 4, 8))
        assertNull(TestDb.tv.family("NEC", 0x12345678, 0))
    }

    @Test
    fun `heater codes are sent once and every remote stays reachable`() {
        val d = TestDb.all.getValue(DeviceCategory.HEATER)
        assertEquals(94, d.scanList(TestKey.POWER, once = true).size)
        assertEquals(4, d.scanList(d.brands.first { it.name == "Lasko" }, TestKey.MUTE, once = true).size)
        val all = List(d.familyCount) { CodeRef.Family(it) } + List(d.rawSetCount) { CodeRef.RawSet(it) }
        for (k in TestKey.entries) {
            val list = d.scanList(k, once = true)
            val groups = list.map { d.sharing(it, k) }
            for (g in groups) assertEquals(1, g.count { it in list })
            assertTrue(groups.flatten().toSet().containsAll(all.filter { d.testSignal(it, k) != null }))
        }
    }

    @Test
    fun `bad file is refused`() {
        assertThrows(IllegalArgumentException::class.java) { IrDatabase(ByteArray(200)) }
        assertThrows(IllegalArgumentException::class.java) { IrDatabase(ByteArray(3)) }
    }

    @Test
    fun `favorites survive a round trip`() {
        val d = TestDb.tv
        val parsed = Favorite("Salon TV ü", DeviceCategory.TV, d.remote(CodeRef.Family(0)))
        val raw = Favorite("Raw", DeviceCategory.AUDIO, d.remote(d.scanList(TestKey.POWER).last { it is CodeRef.RawSet }))
        assertEquals(listOf(parsed, raw), FavoritesJson.read(FavoritesJson.write(listOf(parsed, raw))))
        assertFalse(FavoritesJson.read("[]").any())
    }
}
