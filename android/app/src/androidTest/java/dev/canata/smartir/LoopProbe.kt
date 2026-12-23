package dev.canata.smartir

import android.content.Context
import dev.canata.smartir.core.DeviceCategory
import dev.canata.smartir.core.IrDatabase
import dev.canata.smartir.core.IrEncoder
import dev.canata.smartir.core.IrEvent
import dev.canata.smartir.core.IrSignal
import dev.canata.smartir.core.forPhone
import dev.canata.smartir.link.FlipperLink
import dev.canata.smartir.link.PhoneIr
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.runBlocking

/**
 * Uctan uca olcum: telefon kizilotesi gonderir, Flipper dinler ve cozdugunu Bluetooth'tan
 * bildirir. Once uygulamada Flipper'a bir kez baglanip izin verilmis olmali.
 */
object LoopProbe {
    fun run(targetContext: Context, aim: Int): String {
        val out = StringBuilder("\n")
        val events = LinkedBlockingQueue<IrEvent>()
        val link = FlipperLink(targetContext)
        val phone = PhoneIr(targetContext)
        link.onEvent = { events += it }
        val r = runCatching {
            runBlocking {
                link.connect()
                out.append("baglandi, uygulama ${link.hello().appVersion}\n")
                link.listen(true)
                Thread.sleep(300)
                // Dogrultma: duz bir dizi farkli tasiyicilarla (beklenen: ham 39)
                for (i in 0 until aim) {
                    for (hz in listOf(32000, 34000, 36000, 38000, 40000, 43000, 50000)) {
                        events.clear()
                        phone.send(IrSignal.Raw(hz, 0.33f, List(39) { 1000 }))
                        Thread.sleep(400)
                        out.append("${hz / 1000}k:${events.toList().map { it.signal?.show() ?: "${it.rawCount}" }} ")
                    }
                    out.append("\n")
                }
                for (s in SIGNALS) {
                    events.clear()
                    phone.send(s)
                    val got = generateSequence { events.poll(700, TimeUnit.MILLISECONDS) }.toList()
                    val ok = got.isNotEmpty() && got.all { it.signal == s }
                    out.append("${if (ok) "AYNI " else "FARKLI"} ${s.show()} -> ${got.map { it.signal?.show() ?: "ham ${it.rawCount}" }}\n")
                }
                // Parcalara bolunen uzun ham kayitlar: her cerceve ayri olay olmali
                val raw = DeviceCategory.entries.flatMap { c ->
                    IrDatabase(targetContext.assets.open(c.fileName).use { it.readBytes() }).allRawSignals()
                }.filter { (IrEncoder.encode(it)?.forPhone()?.size ?: 0) > 1 }
                for (s in listOf(0, raw.size / 4, raw.size / 2, raw.size * 3 / 4).map { raw[it] }) {
                    events.clear()
                    phone.send(s)
                    Thread.sleep(700)
                    out.append("ham ${s.timings.size} sure, ${IrEncoder.encode(s)!!.forPhone().size} parca -> " +
                        "${events.toList().map { it.signal?.show() ?: "${it.rawCount}" }}\n")
                }
                link.listen(false)
                // Flipper'in kendisine gonderttir: yalniz kabul edildigi olculur
                val t = System.nanoTime()
                link.send(SIGNALS[0])
                raw.first { it.timings.size > 235 }.let { link.send(it); out.append("Flipper gonderdi: NEC ve ${it.timings.size} surelik ham ") }
                out.append("(${(System.nanoTime() - t) / 1_000_000} ms)\n")
            }
        }
        link.disconnect()
        r.exceptionOrNull()?.let { out.append("HATA $it\n") }
        return out.toString()
    }

    private fun IrSignal.Parsed.show() = "$protocol/${address.toString(16)}/${command.toString(16)}"

    // Ses kis (ya da benzeri) komutlar: yakindaki cihazi acip kapatmaz
    val SIGNALS = listOf(
        IrSignal.Parsed("NEC", 0x04, 0x03), IrSignal.Parsed("NECext", 0xF404, 0xFC03),
        IrSignal.Parsed("Samsung32", 0x07, 0x0B), IrSignal.Parsed("SIRC", 0x01, 0x13),
        IrSignal.Parsed("RC5", 0x01, 0x11), IrSignal.Parsed("RC5", 0x01, 0x11),
        IrSignal.Parsed("RC6", 0x00, 0x11), IrSignal.Parsed("RC6", 0x00, 0x11),
        IrSignal.Parsed("Pioneer", 0xAA, 0x1B),
        IrSignal.Parsed("SIRC15", 0x01, 0x13), IrSignal.Parsed("SIRC20", 0x01, 0x13),
        IrSignal.Parsed("RC5X", 0x01, 0x11), IrSignal.Parsed("RCA", 0x0F, 0x2F),
        IrSignal.Parsed("NEC42", 0x01, 0x13), IrSignal.Parsed("Kaseikyo", 0x00200280, 0x21),
    )
}
