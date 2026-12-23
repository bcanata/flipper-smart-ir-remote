package dev.canata.smartir.core

import java.util.Locale

/** Flipper'in .ir dosya bicimi */
object IrFile {
    fun text(remote: IrRemote): String = buildString {
        append("Filetype: IR signals file\nVersion: 1\n")
        for (b in remote.buttons) {
            append("# \nname: ${b.name}\n")
            when (val s = b.signal) {
                is IrSignal.Parsed -> append(
                    "type: parsed\nprotocol: ${s.protocol}\naddress: ${hex4(s.address)}\ncommand: ${hex4(s.command)}\n",
                )
                is IrSignal.Raw -> append(
                    "type: raw\nfrequency: ${s.frequency}\nduty_cycle: ${String.format(Locale.ROOT, "%.6f", s.duty)}\n" +
                        "data: ${s.timings.joinToString(" ")}\n",
                )
            }
        }
    }

    private fun hex4(v: Long) = (0..3).joinToString(" ") { String.format(Locale.ROOT, "%02X", v shr (8 * it) and 0xFF) }

    /** Flipper'in kabul ettigi dosya adi */
    fun safeName(s: String) =
        s.filter { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '_' || it == '-' }.take(32)
}
