package dev.canata.smartir.core

import java.io.File
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DbFilesTest {
    @get:Rule val tmp = TemporaryFolder()
    private fun bundled(c: DeviceCategory) = File("../../apple/SmartIRApp/Databases", c.fileName).readBytes()
    private val tv = DeviceCategory.TV

    @Test
    fun `info reply and read request`() {
        val p = byteArrayOf(1, 2, 0, 1, 0, 0, 0xEF.toByte(), 0xBE.toByte(), 0xAD.toByte(), 0xDE.toByte(), 4, 0)
        assertEquals(listOf(DbFileInfo(2, 256, 0xDEADBEEF, 4)), DbFileInfo.parse(p))
        assertNull(DbFileInfo.parse(p.copyOf(11)))
        assertNull(DbFileInfo.parse(ByteArray(0)))
        assertArrayEquals(byteArrayOf(3, 0x78, 0x56, 0x34, 0x12, 0xDC.toByte(), 1), Codec.dbRead(3, 0x12345678))
    }

    @Test
    fun `download offer, install and remove`() {
        val files = DbFiles(File(tmp.root, "db"), ::bundled)
        // Flipper'daki "genis" surum yerine baska bir gecerli veritabani
        val other = bundled(DeviceCategory.AUDIO)
        val info = DbFileInfo(0, other.size.toLong(), crc32(other), IrDatabase.VERSION)
        val same = DbFileInfo(1, other.size.toLong(), crc32(other), IrDatabase.VERSION)
        val all = listOf(info, same, info.copy(category = 9), info.copy(category = 2, format = 99), info.copy(category = 3, size = 1L shl 31))
        assertEquals(mapOf(tv to info), files.pending(all))
        assertFalse(files.open(tv).second)

        files.install(tv, other)
        assertTrue(files.open(tv).second)
        assertEquals(setOf(tv), files.installed())
        assertTrue(files.pending(all).isEmpty())

        assertThrows(Exception::class.java) { files.install(tv, other.copyOf(500)) }
        assertTrue(files.open(tv).second)
        File(tmp.root, "db/tv.uir").writeBytes(ByteArray(10))
        assertFalse(files.open(tv).second)

        files.remove(tv)
        assertTrue(files.installed().isEmpty())
    }

    @Test
    fun `extended databases of the Flipper app can be read`() {
        // files/ Flipper paketindeki genisletilmis surumdur (uygulamaya girmez)
        for (c in DeviceCategory.entries) {
            val f = File("../../files", c.fileName)
            if (!f.exists()) continue
            val d = IrDatabase(f.readBytes())
            for (k in TestKey.entries) d.scanList(k).forEach { IrEncoder.encode(d.testSignal(it, k)!!)!!; d.remote(it) }
        }
    }
}
