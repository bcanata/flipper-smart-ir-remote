package dev.canata.smartir

import android.app.Activity
import android.app.Instrumentation
import android.hardware.ConsumerIrManager
import android.os.Bundle
import android.os.SystemClock
import dev.canata.smartir.core.DeviceCategory
import dev.canata.smartir.core.IrDatabase
import dev.canata.smartir.core.IrEncoder
import dev.canata.smartir.core.IrSignal
import dev.canata.smartir.core.forPhone
import dev.canata.smartir.link.PhoneIr
import kotlinx.coroutines.runBlocking

/**
 * Telefonun kizilotesi vericisini olcer. Android, surucunun reddettigi kalibi uygulamaya
 * bildirmez; gercekten gonderilen kalip kendi suresi kadar bekletir, reddedilen hemen doner.
 */
class IrProbe : Instrumentation() {
    private var loop = false
    private var aim = 0

    override fun onCreate(args: Bundle?) {
        super.onCreate(args)
        loop = args?.getString("test") == "loop"
        aim = args?.getString("aim")?.toIntOrNull() ?: 0
        start()
    }

    override fun onStart() {
        if (loop) return finish(Activity.RESULT_OK, Bundle().apply { putString("sonuc", LoopProbe.run(targetContext, aim)) })
        val ir = targetContext.getSystemService(ConsumerIrManager::class.java)
        val out = StringBuilder("\n")
        fun send(name: String, hz: Int, t: IntArray) {
            val a = SystemClock.elapsedRealtimeNanos()
            val e = runCatching { ir.transmit(hz, t) }.exceptionOrNull()
            val ms = (SystemClock.elapsedRealtimeNanos() - a) / 1_000_000
            out.append("$name hz=$hz adet=${t.size} sinyal=${t.sumOf { it.toLong() } / 1000}ms cagri=${ms}ms ${e ?: ""}\n")
            SystemClock.sleep(60)
        }
        // Hicbir protokole uymayan esit isaret/bosluk dizisi
        for (hz in listOf(38000, 56000)) for (ms in listOf(20, 50, 70, 80, 100, 106, 112, 150, 300, 600, 1500)) {
            send("dizi", hz, IntArray(ms) { 1000 })
        }
        send("bosluk", 38000, intArrayOf(1000, 1000, 1000, 90_000, 1000, 20_000))
        // Uygulamanin kendi yolu: veritabanindan kisa, uzun ve cok uzun kayitlar
        val phone = PhoneIr(targetContext)
        out.append("araliklar ${phone.ranges}\n")
        val raw = DeviceCategory.entries.flatMap { c ->
            IrDatabase(targetContext.assets.open(c.fileName).use { it.readBytes() }).allRawSignals()
        }.sortedBy { s -> s.timings.sumOf { it.toLong() } }
        val picks = listOf(0, raw.size / 3, raw.size / 2, raw.size * 3 / 4, raw.size * 9 / 10, raw.lastIndex).map { raw[it] }
        for (s in picks + listOf(IrSignal.Parsed("SIRC20", 1, 2), IrSignal.Parsed("Pioneer", 1, 2), IrSignal.Parsed("RC6", 1, 2))) {
            val a = SystemClock.elapsedRealtimeNanos()
            val e = runCatching { runBlocking { phone.send(s) } }.exceptionOrNull()
            val ms = (SystemClock.elapsedRealtimeNanos() - a) / 1_000_000
            val p = IrEncoder.encode(s)!!
            out.append("uygulama hz=${p.frequency} parca=${p.forPhone().size} sinyal=${p.durationUs / 1000}ms cagri=${ms}ms ${e ?: "tamam"}\n")
        }
        finish(Activity.RESULT_OK, Bundle().apply { putString("sonuc", out.toString()) })
    }
}
