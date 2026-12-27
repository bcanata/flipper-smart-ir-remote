package dev.canata.smartir.core

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * .uir (surum 4) okuyucusu. Bicim uir_db.h ile birebir aynidir (little-endian);
 * davranis iPhone uygulamasindaki IrDatabase.swift ile aynidir.
 */
class IrDatabase(bytes: ByteArray) {
    private val b: ByteBuffer = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)

    private class Family(
        val proto: Int, val testMask: Int, val set: Int, val address: Long,
        val cmdFirst: Int, val cmdCount: Int, val test: LongArray,
    )

    private class RawSet(val name: String, val first: Int, val count: Int, val test: IntArray, val scan: Int)

    private val protocols: List<String>
    private val names: List<String>
    private val families: List<Family>
    private val rawSets: List<RawSet>
    private val setCount: Int
    private val cmdCount: Int
    private val rawCount: Int
    private val brandCodeCount: Int
    private val offSet: Int
    private val offCmd: Int
    private val offRaw: Int
    private val offBrand: Int
    private val offBrandCode: Int
    val brands: List<Brand>

    init {
        require(bytes.size >= HEADER && str(0, 4) == "UIR1" && u16(4) == VERSION) { "invalid database" }
        val nProto = u16(6)
        val nName = u16(8)
        setCount = u16(10)
        val nFam = u16(12)
        cmdCount = i32(16)
        val offProto = i32(20)
        val offName = i32(24)
        offSet = i32(28)
        val offFam = i32(32)
        offCmd = i32(36)
        val nRawSet = u16(40)
        rawCount = i32(44)
        val offRawSet = i32(48)
        offRaw = i32(52)
        val nBrand = u16(60)
        brandCodeCount = u16(62)
        offBrand = i32(64)
        offBrandCode = i32(68)

        protocols = List(nProto) { str(offProto + it * 16, 16) }
        names = List(nName) { str(offName + it * 12, 12) }
        families = List(nFam) {
            val o = offFam + it * 28
            Family(
                u8(o), u8(o + 1), u16(o + 2), u32(o + 4), i32(o + 8), u16(o + 12),
                LongArray(3) { t -> u32(o + 16 + 4 * t) },
            )
        }
        rawSets = List(nRawSet) {
            val o = offRawSet + it * 48
            RawSet(str(o, 32), u16(o + 32), u16(o + 34), IntArray(3) { t -> u16(o + 36 + 2 * t) }, u16(o + 42))
        }
        brands = List(nBrand) {
            val o = offBrand + it * 32
            Brand(it, str(o, 24), u16(o + 26), u16(o + 28))
        }
    }

    val familyCount get() = families.size
    val rawSetCount get() = rawSets.size

    // ---- Tarama listeleri

    /** Bu deneme tusu olan butun aileler (yaygin olanlar once), sonra ham setler. */
    fun scanList(key: TestKey, once: Boolean = false): List<CodeRef> {
        val bit = 1 shl key.ordinal
        val parsed = families.indices.filter { families[it].testMask and bit != 0 && supported(families[it]) }
            .map { CodeRef.Family(it) }
        val raw = rawSets.indices.filter { rawSets[it].scan and bit != 0 }.map { CodeRef.RawSet(it) }
        // isiticida (once) en yaygin kodlar ham setlerde: onlar basta
        return if (once) raw + unique(parsed, key) else parsed + raw
    }

    fun codes(brand: Brand): List<CodeRef> {
        val o = offBrand + brand.id * 32
        val first = u16(o + 24)
        val n = u16(o + 26)
        if (first + n > brandCodeCount) return emptyList()
        return List(n) { CodeRef.of(u16(offBrandCode + (first + it) * 2)) }
    }

    fun scanList(brand: Brand, key: TestKey, once: Boolean = false): List<CodeRef> =
        codes(brand).filter { testSignal(it, key) != null }.let { if (once) unique(it, key) else it }

    // ---- Ayni kodu kullanan kumandalar

    /** Tepki veren kodu kullanan butun kumandalar (kendisi dahil). */
    fun sharing(code: CodeRef, key: TestKey, brand: Brand? = null): List<CodeRef> {
        val all = brand?.let { codes(it) } ?: (families.indices.map { CodeRef.Family(it) } + rawSets.indices.map { CodeRef.RawSet(it) })
        val s = testSignal(code, key)
        return all.filter { it == code || same(s, testSignal(it, key)) }
    }

    private fun unique(list: List<CodeRef>, key: TestKey): List<CodeRef> {
        val seen = ArrayList<IrSignal?>()
        return list.filter { c -> testSignal(c, key).let { s -> seen.none { same(it, s) }.also { new -> if (new) seen += s } } }
    }

    /** Ham kayitlarda uir_db.c uir_sure_benzer ile birebir ayni kural. */
    private fun same(a: IrSignal?, b: IrSignal?): Boolean {
        if (a !is IrSignal.Raw || b !is IrSignal.Raw) return a != null && a == b
        val x = a.timings
        val y = b.timings
        val n = minOf(x.size, y.size, 160)
        if (n < 16 || (x.size != y.size && n < 24)) return false
        return (0 until n).all { i ->
            (x[i] > 5000 && y[i] > 5000) || kotlin.math.abs(x[i] - y[i]) <= maxOf(150, maxOf(x[i], y[i]) / 4)
        }
    }

    // ---- Sinyaller

    fun testSignal(code: CodeRef, key: TestKey): IrSignal? = when (code) {
        is CodeRef.Family -> {
            val f = families[code.index]
            if (f.testMask and (1 shl key.ordinal) == 0 || !supported(f)) null
            else IrSignal.Parsed(protocols[f.proto], f.address, f.test[key.ordinal])
        }
        is CodeRef.RawSet -> rawSets[code.index].test[key.ordinal].let { if (it == 0xFFFF) null else rawSignal(it) }
    }

    fun title(code: CodeRef): String = when (code) {
        is CodeRef.Family -> setTitle(families[code.index].set)
        is CodeRef.RawSet -> rawSets[code.index].name
    }

    fun describe(code: CodeRef): String = when (code) {
        is CodeRef.Family -> families[code.index].let {
            "${protocols.getOrElse(it.proto) { "?" }} · addr ${it.address.toString(16).uppercase()}"
        }
        is CodeRef.RawSet -> "RAW"
    }

    // ---- Kumanda

    /** Setin butun ailelerinden adli tuslar; ayni ad bir kez alinir. */
    fun remote(code: CodeRef): IrRemote {
        val buttons = LinkedHashMap<String, IrButton>()
        when (code) {
            is CodeRef.Family -> {
                val set = families[code.index].set
                if (set >= setCount) return IrRemote("?", emptyList())
                val o = offSet + set * 40
                val first = u16(o + 32)
                for (i in first until first + u8(o + 34)) {
                    val f = families.getOrNull(i) ?: continue
                    if (!supported(f)) continue
                    for (c in commands(f)) {
                        val name = names.getOrNull(c.second) ?: continue
                        if (name !in buttons) {
                            buttons[name] = IrButton(name, IrSignal.Parsed(protocols[f.proto], f.address, c.first))
                        }
                    }
                }
            }
            is CodeRef.RawSet -> {
                val s = rawSets[code.index]
                for (i in s.first until s.first + s.count) {
                    if (i >= rawCount) break
                    val name = names.getOrNull(u8(offRaw + i * 16 + 6)) ?: continue
                    if (name in buttons) continue
                    rawSignal(i)?.let { buttons[name] = IrButton(name, it) }
                }
            }
        }
        return IrRemote(title(code), buttons.values.toList())
    }

    /** Tani: cozulen (protokol, adres) ile aileyi bul; adresi paylasanlarda komutu taniyan secilir. */
    fun family(protocol: String, address: Long, command: Long): CodeRef? {
        val all = families.indices.filter { families[it].address == address && protocols.getOrNull(families[it].proto) == protocol }
        return (all.firstOrNull { i -> commands(families[i]).any { it.first == command } } ?: all.firstOrNull())?.let { CodeRef.Family(it) }
    }

    /** Testler icin: ailenin protokolu, adresi ve butun komutlari (adsizlar dahil). */
    internal fun familyCommands(i: Int): Triple<String, Long, List<Long>> =
        families[i].let { f -> Triple(protocols[f.proto], f.address, commands(f).map { it.first }) }

    internal fun allRawSignals(): List<IrSignal.Raw> = (0 until rawCount).mapNotNull { rawSignal(it) }

    // ---- Yardimcilar

    private fun supported(f: Family) = protocols.getOrNull(f.proto) in IrEncoder.PROTOCOLS

    /** (komut, ad indeksi) */
    private fun commands(f: Family): List<Pair<Long, Int>> {
        if (f.cmdFirst + f.cmdCount > cmdCount) return emptyList()
        return List(f.cmdCount) { val o = offCmd + (f.cmdFirst + it) * 8; u32(o) to u8(o + 4) }
    }

    private fun rawSignal(i: Int): IrSignal.Raw? {
        if (i >= rawCount) return null
        val o = offRaw + i * 16
        val data = i32(o)
        val n = u16(o + 4)
        if (n == 0) return null
        return IrSignal.Raw(i32(o + 8), b.getFloat(o + 12), List(n) { u16(data + 2 * it) })
    }

    private fun setTitle(i: Int) = if (i < setCount) str(offSet + i * 40, 32) else "?"

    private fun u8(o: Int) = b.get(o).toInt() and 0xFF
    private fun u16(o: Int) = b.getShort(o).toInt() and 0xFFFF
    private fun u32(o: Int) = b.getInt(o).toLong() and 0xFFFFFFFFL
    private fun i32(o: Int) = b.getInt(o)
    private fun str(o: Int, max: Int): String {
        var n = 0
        while (n < max && b.get(o + n) != 0.toByte()) n++
        return String(ByteArray(n) { b.get(o + it) }, Charsets.UTF_8)
    }

    companion object {
        private const val HEADER = 128
        const val VERSION = 4
    }
}
