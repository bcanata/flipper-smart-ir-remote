package dev.canata.smartir.core

import java.io.ByteArrayOutputStream

/** Telefon baglantisi cerceveleri (docs/PROTOCOL.md, uir_proto.c). */
class Frame(val type: Int, val id: Int, val payload: ByteArray)

object Msg {
    const val HELLO = 0x01
    const val SEND = 0x02
    const val SEND_RAW = 0x03
    const val LISTEN = 0x04
    const val FILE_BEGIN = 0x05
    const val FILE_DATA = 0x06
    const val FILE_END = 0x07
    const val PING = 0x08
    const val DB_INFO = 0x09
    const val DB_READ = 0x0A
    const val RESULT = 0x80
    const val HELLO_RESP = 0x81
    const val DB_INFO_RESP = 0x82
    const val DB_DATA = 0x83
    const val IR_EVENT = 0x90
}

object Codec {
    const val SOF = 0xA5
    const val MAX_PAYLOAD = 480
    const val TOKEN_SIZE = 16

    /** Bir SEND_RAW cercevesine sigan sure sayisi */
    const val RAW_CHUNK = (MAX_PAYLOAD - 9) / 2
    const val RAW_MAX = 1024

    fun dbRead(category: Int, offset: Int, length: Int = MAX_PAYLOAD - 4): ByteArray = byteArrayOf(
        category.toByte(), offset.toByte(), (offset shr 8).toByte(), (offset shr 16).toByte(), (offset shr 24).toByte(),
        length.toByte(), (length shr 8).toByte(),
    )

    fun crc8(d: ByteArray, from: Int, n: Int): Int {
        var crc = 0
        for (i in from until from + n) {
            crc = crc xor (d[i].toInt() and 0xFF)
            repeat(8) { crc = (if (crc and 0x80 != 0) (crc shl 1) xor 0x07 else crc shl 1) and 0xFF }
        }
        return crc
    }

    fun encode(type: Int, id: Int, payload: ByteArray = ByteArray(0)): ByteArray {
        require(payload.size <= MAX_PAYLOAD)
        val out = ByteArray(payload.size + 6)
        out[0] = SOF.toByte()
        out[1] = type.toByte()
        out[2] = id.toByte()
        out[3] = payload.size.toByte()
        out[4] = (payload.size shr 8).toByte()
        payload.copyInto(out, 5)
        out[out.lastIndex] = crc8(out, 1, payload.size + 4).toByte()
        return out
    }

    /** Akistan cerceve toplayici; bozuk cercevede bir sonraki SOF'a kayar. */
    class Decoder {
        private var buf = ByteArray(0)

        fun reset() { buf = ByteArray(0) }

        fun feed(data: ByteArray): List<Frame> {
            buf += data
            val out = ArrayList<Frame>()
            var i = 0
            while (i < buf.size) {
                if (buf[i] != SOF.toByte()) { i++; continue }
                if (buf.size - i < 5) break
                val n = (buf[i + 3].toInt() and 0xFF) or ((buf[i + 4].toInt() and 0xFF) shl 8)
                if (n > MAX_PAYLOAD) { i++; continue }
                if (buf.size - i < n + 6) break
                if (crc8(buf, i + 1, n + 4) != (buf[i + 5 + n].toInt() and 0xFF)) { i++; continue }
                out += Frame(
                    buf[i + 1].toInt() and 0xFF, buf[i + 2].toInt() and 0xFF, buf.copyOfRange(i + 5, i + 5 + n),
                )
                i += n + 6
            }
            buf = buf.copyOfRange(i.coerceAtMost(buf.size), buf.size)
            return out
        }
    }

    // ---- Istek yukleri

    fun hello(clientName: String, token: ByteArray?): ByteArray = Out()
        .str(clientName.filter { it.code in 32..126 }.take(15))
        .bytes(token?.takeIf { it.size == TOKEN_SIZE } ?: ByteArray(TOKEN_SIZE)).done()

    fun send(s: IrSignal.Parsed): ByteArray = Out().str(s.protocol).u32(s.address).u32(s.command).done()

    /** Ham sinyal en fazla 235 surelik parcalara bolunur. */
    fun sendRaw(s: IrSignal.Raw): List<ByteArray> {
        val t = s.timings.take(RAW_MAX)
        val duty = (s.duty * 100).toInt().coerceIn(1, 100)
        return t.chunked(RAW_CHUNK).mapIndexed { i, part ->
            val o = Out().u32(s.frequency.toLong()).u8(duty).u16(t.size).u16(i * RAW_CHUNK)
            part.forEach { o.u16(it.coerceAtMost(0xFFFF)) }
            o.done()
        }
    }

    fun fileBegin(name: String, favorite: Boolean): ByteArray =
        Out().str(name.take(32)).u8(if (favorite) 1 else 0).done()

    private class Out {
        private val o = ByteArrayOutputStream()
        fun u8(v: Int) = apply { o.write(v) }
        fun u16(v: Int) = u8(v).u8(v shr 8)
        fun u32(v: Long) = u16((v and 0xFFFF).toInt()).u16((v shr 16 and 0xFFFF).toInt())
        fun bytes(b: ByteArray) = apply { o.write(b, 0, b.size) }
        fun str(s: String) = s.toByteArray(Charsets.UTF_8).let { u8(it.size).bytes(it) }
        fun done(): ByteArray = o.toByteArray()
    }
}

/** Eksik veride 0 / bos doner (FlipperLink.swift Reader ile ayni). */
class Reader(private val b: ByteArray) {
    var pos = 0
        private set
    val remaining get() = (b.size - pos).coerceAtLeast(0)
    fun u8(): Int = if (pos < b.size) b[pos++].toInt() and 0xFF else 0
    fun u16(): Int = u8() or (u8() shl 8)
    fun u32(): Long = u16().toLong() or (u16().toLong() shl 16)
    fun bytes(n: Int): ByteArray {
        val end = (pos + n).coerceAtMost(b.size)
        return b.copyOfRange(pos.coerceAtMost(b.size), end).also { pos = end }
    }
    fun str(): String = String(bytes(u8()), Charsets.UTF_8)
}

data class HelloInfo(
    val protocolVersion: Int, val appVersion: String, val deviceName: String,
    val approval: Approval, val newToken: ByteArray?,
) {
    enum class Approval { PENDING, APPROVED, DENIED }

    companion object {
        fun parse(p: ByteArray): HelloInfo? {
            if (p.size < 4) return null
            val r = Reader(p)
            val v = r.u8()
            r.u16() // en buyuk yuk
            val app = r.str()
            val dev = r.str()
            if (v < 3) return HelloInfo(v, app, dev, Approval.APPROVED, null) // eski surum: onay adimi yok
            val approval = when (r.u8()) {
                0 -> Approval.PENDING
                1 -> Approval.APPROVED
                else -> Approval.DENIED
            }
            val token = if (approval == Approval.APPROVED && r.remaining >= Codec.TOKEN_SIZE) r.bytes(Codec.TOKEN_SIZE) else null
            return HelloInfo(v, app, dev, approval, token)
        }
    }
}

/** Flipper'in alicisindan gelen olay */
data class IrEvent(val signal: IrSignal.Parsed?, val rawCount: Int) {
    companion object {
        fun parse(p: ByteArray): IrEvent? {
            if (p.isEmpty()) return null
            val r = Reader(p)
            return if (r.u8() == 1) IrEvent(IrSignal.Parsed(r.str(), r.u32(), r.u32()), 0) else IrEvent(null, r.u16())
        }
    }
}
