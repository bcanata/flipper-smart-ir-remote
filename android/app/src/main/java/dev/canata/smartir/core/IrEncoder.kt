package dev.canata.smartir.core

/** Vericiye verilecek kalip: isikla baslar, isik/bosluk doner; mikrosaniye. */
class IrPattern(val frequency: Int, val timings: IntArray) {
    val durationUs: Long get() = timings.sumOf { it.toLong() }
}

/**
 * Flipper'in kizilotesi kodlayicilarinin Kotlin karsiligi (zamanlamalar Unleashed
 * lib/infrared/encoder_decoder'dan, GPL-3.0). Sonuc, Flipper'in infrared_send() ile
 * gonderdigi sureyle ayni olmalidir; IrEncoderTest bunu butun veritabani icin sinar.
 */
object IrEncoder {
    val PROTOCOLS = setOf(
        "NEC", "NECext", "NEC42", "NEC42ext", "Samsung32", "RC5", "RC5X", "RC6",
        "SIRC", "SIRC15", "SIRC20", "Kaseikyo", "RCA", "Pioneer",
    )

    fun hasToggle(protocol: String) = protocol.startsWith("RC5") || protocol == "RC6"

    /** toggle yalniz RC5/RC5X/RC6 icin anlamlidir: her yeni basista degismelidir. */
    fun encode(s: IrSignal, toggle: Boolean = false): IrPattern? = when (s) {
        is IrSignal.Raw -> if (s.timings.isEmpty()) null else IrPattern(s.frequency, s.timings.toIntArray())
        is IrSignal.Parsed -> encode(s.protocol, s.address, s.command, toggle)
    }

    fun encode(protocol: String, address: Long, command: Long, toggle: Boolean = false): IrPattern? {
        val a = address
        val c = command
        return when (protocol) {
            "NEC" -> nec(byteAndInverse(a) or (byteAndInverse(c) shl 16), 32)
            "NECext" -> nec((a and 0xFFFF) or ((c and 0xFFFF) shl 16), 32)
            "NEC42" -> nec(
                (a and 0x1FFF) or ((a.inv() and 0x1FFF) shl 13) or ((c and 0xFF) shl 26) or
                    ((c.inv() and 0xFF) shl 34), 42,
            )
            "NEC42ext" -> nec((a and 0x3FFFFFF) or ((c and 0xFFFF) shl 26), 42)
            "Samsung32" -> Writer(38000).apply {
                add(4500, 4500)
                distance((a and 0xFF) or ((a and 0xFF) shl 8) or (byteAndInverse(c) shl 16), 32, 550, 550, 1650)
                mark(550)
            }.build()
            "RC5", "RC5X" -> Writer(36000).apply {
                // MSB once: S1, S2 (RC5X'te 0), toggle, 5 adres, 6 komut. 1 = bosluk+isik
                val bits = (1L shl 13) or (if (protocol == "RC5") 1L shl 12 else 0L) or
                    (if (toggle) 1L shl 11 else 0L) or ((a and 0x1F) shl 6) or (c and 0x3F)
                for (i in 13 downTo 0) biphase(bits shr i and 1 == 0L, 888)
            }.build()
            "RC6" -> Writer(36000).apply {
                add(2666, 889)
                // MSB once: baslangic 1, kip 000, toggle (cift sure), 8 adres, 8 komut. 1 = isik+bosluk
                val bits = (1L shl 20) or (if (toggle) 1L shl 16 else 0L) or ((a and 0xFF) shl 8) or (c and 0xFF)
                for (i in 20 downTo 0) biphase(bits shr i and 1 == 1L, if (i == 16) 888 else 444)
            }.build()
            "SIRC" -> sirc((c and 0x7F) or ((a and 0x1F) shl 7), 12)
            "SIRC15" -> sirc((c and 0x7F) or ((a and 0xFF) shl 7), 15)
            "SIRC20" -> sirc((c and 0x7F) or ((a and 0x1FFF) shl 7), 20)
            "Kaseikyo" -> kaseikyo(a, c)
            "RCA" -> Writer(38000).apply {
                add(4000, 4000)
                distance(
                    (a and 0xF) or ((c and 0xFF) shl 4) or ((a.inv() and 0xF) shl 12) or ((c.inv() and 0xFF) shl 16),
                    24, 500, 1000, 2000,
                )
                mark(500)
            }.build()
            "Pioneer" -> Writer(40000).apply {
                repeat(2) { i ->
                    if (i > 0) space(26000)
                    add(8500, 4225)
                    distance(byteAndInverse(a) or (byteAndInverse(c) shl 16), 33, 500, 500, 1500)
                }
            }.build()
            else -> null
        }
    }

    private fun byteAndInverse(v: Long) = (v and 0xFF) or ((v.inv() and 0xFF) shl 8)

    private fun nec(data: Long, bits: Int) = Writer(38000).apply {
        add(9000, 4500)
        distance(data, bits, 560, 560, 1690)
        mark(560)
    }.build()

    /** Sony: darbe genisligi; cerceve 45 ms'de bir, uc kez. */
    private fun sirc(data: Long, bits: Int) = Writer(40000).apply {
        repeat(3) {
            val start = total
            add(2400, 600)
            for (i in 0 until bits) {
                mark(if (data shr i and 1 == 1L) 1200 else 600)
                if (i < bits - 1) space(600)
            }
            space((45000 - (total - start)).toInt())
        }
    }.build()

    private fun kaseikyo(a: Long, c: Long): IrPattern {
        val vendor = (a shr 8 and 0xFFFF).toInt()
        val cmd = (c and 0xFFFF).toInt()
        val d = IntArray(6)
        d[0] = vendor and 0xFF
        d[1] = vendor shr 8
        val p = d[0] xor d[1]
        d[2] = ((p and 0xF) xor (p shr 4)) or ((a shr 4 and 0xF).toInt() shl 4)
        d[3] = (a and 0xF).toInt() or ((cmd and 0xF) shl 4)
        d[4] = (((a shr 24 and 3).toInt() shl 6) or (cmd shr 4 and 0xFF)) and 0xFF
        d[5] = d[2] xor d[3] xor d[4]
        return Writer(38000).apply {
            add(3456, 1728)
            for (v in d) distance(v.toLong(), 8, 432, 432, 1296)
            mark(432)
        }.build()
    }

    /** Ayni seviyedeki komsu sureleri birlestirir; bastaki ve sondaki boslugu atar. */
    private class Writer(val frequency: Int) {
        private val out = ArrayList<Int>()
        var total = 0L
            private set

        fun mark(us: Int) = put(true, us)
        fun space(us: Int) = put(false, us)
        fun add(mark: Int, space: Int) { mark(mark); space(space) }

        fun distance(data: Long, bits: Int, mark: Int, space0: Int, space1: Int) {
            for (i in 0 until bits) add(mark, if (data shr i and 1 == 1L) space1 else space0)
        }

        fun biphase(markFirst: Boolean, half: Int) { put(markFirst, half); put(!markFirst, half) }

        private fun put(level: Boolean, us: Int) {
            total += us
            val lastIsMark = out.size % 2 == 1
            when {
                out.isEmpty() -> if (level) out += us
                level == lastIsMark -> out[out.lastIndex] += us
                else -> out += us
            }
        }

        fun build(): IrPattern {
            if (out.size % 2 == 0) out.removeAt(out.lastIndex)
            return IrPattern(frequency, out.toIntArray())
        }
    }
}

/** Tek seferde gonderilecek kalip (bosluk ile biter) ve ardindan beklenecek sure */
class PhoneChunk(val timings: IntArray, val gapUs: Int)

/**
 * ConsumerIrManager icin kalip. Toplam 2 saniyenin altinda tutulur ve uzun sinyaller cerceve
 * araliklarindan bolunur: bazi suruculer (Mi Note 10 Lite'ta olculdu) 200 ms civarindan uzun
 * kaliplari reddeder. Uzun ham kayitlarin sonu kesilirse kaybolan, ayni cercevenin tekrarlaridir.
 */
fun IrPattern.forPhone(maxUs: Long = 1_900_000, chunkUs: Long = 150_000): List<PhoneChunk> {
    val t = IntArray(timings.size + timings.size % 2) { timings.getOrElse(it) { END_GAP_US }.coerceAtLeast(1) }
    // Isaret + bosluk ciftlerinden cerceveler
    val frames = mutableListOf<IntRange>()
    fun us(r: IntRange) = r.sumOf { t[it].toLong() }
    fun split(r: IntRange, gapUs: Int): List<IntRange> {
        var from = r.first
        return (r.first + 1..r.last step 2).filter { t[it] >= gapUs || it == r.last }.map { i -> (from..i).also { from = i + 1 } }
    }
    // Vantilator kumandalarinda cerceve araligi 7 ms civarinda: yalniz sigmayan parca daha kisa bosluktan bolunur
    for (f in split(t.indices, FRAME_GAP_US)) frames += if (us(f) > chunkUs) split(f, SHORT_FRAME_GAP_US) else listOf(f)
    val out = mutableListOf<PhoneChunk>()
    var total = 0L
    var cur: IntRange? = null
    fun flush() {
        val r = cur ?: return
        val p = t.copyOfRange(r.first, r.last + 1)
        // Aradaki uzun boslugu surucuye degil zamanlayiciya birak
        val gap = (p.last() - TAIL_US).coerceAtLeast(0)
        p[p.lastIndex] -= gap
        out += PhoneChunk(p, gap)
        cur = null
    }
    for (f in frames) {
        if (total + us(f) > maxUs) break
        total += us(f)
        val c = cur
        if (c != null && us(c.first..f.last) > chunkUs) flush()
        cur = (cur?.first ?: f.first)..f.last
    }
    flush()
    return out
}

private const val END_GAP_US = 10_000
private const val FRAME_GAP_US = 8_000
private const val SHORT_FRAME_GAP_US = 6_000 // NEC basligindaki 4,5 ms boslugun uzerinde
private const val TAIL_US = 1_000
