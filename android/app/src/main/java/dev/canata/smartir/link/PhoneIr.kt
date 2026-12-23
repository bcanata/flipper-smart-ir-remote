package dev.canata.smartir.link

import android.content.Context
import android.hardware.ConsumerIrManager
import dev.canata.smartir.core.IrEncoder
import dev.canata.smartir.core.IrSignal
import dev.canata.smartir.core.forPhone
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Telefonun kendi kizilotesi vericisi. Android'de kizilotesi ALMA icin genel bir API yoktur. */
class PhoneIr(context: Context) {
    private val manager = context.getSystemService(ConsumerIrManager::class.java)
    private val lock = Mutex()
    private var toggle = false

    val available: Boolean = runCatching { manager?.hasIrEmitter() == true }.getOrDefault(false)

    /** Desteklenen tasiyici araliklari (Hz); bos: telefon bildirmiyor */
    val ranges: List<IntRange> = if (!available) emptyList() else runCatching {
        manager!!.carrierFrequencies.orEmpty().map { it.minFrequency..it.maxFrequency }
    }.getOrDefault(emptyList())

    fun supports(s: IrSignal): Boolean {
        val f = IrEncoder.encode(s)?.frequency ?: return false
        return ranges.isEmpty() || ranges.any { f in it }
    }

    /** Sinyal bitene kadar bekler. */
    suspend fun send(s: IrSignal) = lock.withLock {
        val p = IrEncoder.encode(s, toggle) ?: throw LinkException(LinkError.UNSUPPORTED)
        // RC5/RC6: her basis yeni bir basis sayilsin (Flipper'da toggle hep 0'dir)
        if (s is IrSignal.Parsed && IrEncoder.hasToggle(s.protocol)) toggle = !toggle
        withContext(Dispatchers.IO) {
            for (c in p.forPhone()) {
                val start = System.nanoTime()
                manager!!.transmit(p.frequency, c.timings)
                // transmit bazi telefonlarda sinyal bitmeden doner; sureyi bastan say
                val end = start + (c.timings.sumOf { it.toLong() } + c.gapUs) * 1000
                val left = end - System.nanoTime()
                if (left > 0) Thread.sleep(left / 1_000_000, (left % 1_000_000).toInt())
            }
        }
    }
}
