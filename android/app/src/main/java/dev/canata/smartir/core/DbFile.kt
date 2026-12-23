package dev.canata.smartir.core

import java.io.File
import java.util.zip.CRC32

fun crc32(d: ByteArray): Long = CRC32().apply { update(d) }.value

/** Flipper'daki bir kategori veritabani (DB_INFO, protokol v2) */
data class DbFileInfo(val category: Int, val size: Long, val crc32: Long, val format: Int) {
    companion object {
        fun parse(p: ByteArray): List<DbFileInfo>? {
            if (p.isEmpty()) return null
            val r = Reader(p)
            val n = r.u8()
            if (p.size < 1 + n * 11) return null
            return List(n) { DbFileInfo(r.u8(), r.u32(), r.u32(), r.u16()) }
        }
    }
}

/** Paketteki (CC0) veritabanlari ve Flipper'dan indirilen genisletilmis surumleri. */
class DbFiles(private val dir: File, private val bundled: (DeviceCategory) -> ByteArray) {
    private val crcs = mutableMapOf<DeviceCategory, Long>()

    private fun file(c: DeviceCategory) = File(dir, c.fileName)

    /** Indirilen dosya acilamiyorsa paketteki kullanilir. */
    fun open(c: DeviceCategory): Pair<IrDatabase, Boolean> {
        val f = file(c)
        if (f.exists()) runCatching { IrDatabase(f.readBytes()) }.getOrNull()?.let { return it to true }
        return IrDatabase(bundled(c)) to false
    }

    fun installed(): Set<DeviceCategory> = DeviceCategory.entries.filter { file(it).exists() }.toSet()

    /** Flipper'da bizdekinden farkli olan (indirilebilecek) kategoriler */
    fun pending(infos: List<DbFileInfo>): Map<DeviceCategory, DbFileInfo> = buildMap {
        for (i in infos) {
            // Flipper'in kategori sirasi DeviceCategory ile aynidir
            val c = DeviceCategory.entries.getOrNull(i.category) ?: continue
            if (i.size !in 1..MAX_SIZE || i.format != IrDatabase.VERSION) continue
            if (file(c).exists() && crc32(file(c).readBytes()) == i.crc32) continue
            if (crcs.getOrPut(c) { crc32(bundled(c)) } == i.crc32) continue
            put(c, i)
        }
    }

    /** Acilamayan veritabani kaydedilmez. */
    fun install(c: DeviceCategory, data: ByteArray) {
        IrDatabase(data)
        dir.mkdirs()
        val tmp = File(dir, c.fileName + ".tmp")
        tmp.writeBytes(data)
        check(tmp.renameTo(file(c)))
    }

    fun remove(c: DeviceCategory) { file(c).delete() }

    companion object {
        const val MAX_SIZE = 8L * 1024 * 1024
    }
}
