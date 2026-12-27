package dev.canata.smartir.core

/** Dosya adlari Flipper ve iPhone uygulamasiyla aynidir. */
enum class DeviceCategory(val id: String) {
    TV("tv"), AUDIO("ses"), PROJECTOR("projeksiyon"), SET_TOP_BOX("uydu"), HEATER("isitici");

    val fileName get() = "$id.uir"

    /** Isitici/vantilator: tarama kendiliginden ilerlemez, ayni kod bir kez denenir (Flipper uygulamasiyla ayni). */
    val oneByOne get() = this == HEATER

    companion object {
        fun of(id: String?) = entries.firstOrNull { it.id == id } ?: TV
    }
}

/** Deneme tusu; sira UirFam.test_cmd / UirHamSet.test indeksidir. Isiticida MUTE = Swing, VOLUME_UP = Timer. */
enum class TestKey { POWER, MUTE, VOLUME_UP }

sealed interface IrSignal {
    /** Adres ve komut isaretsiz 32 bittir. */
    data class Parsed(val protocol: String, val address: Long, val command: Long) : IrSignal

    /** Sureler mikrosaniye, isikla baslar. */
    data class Raw(val frequency: Int, val duty: Float, val timings: List<Int>) : IrSignal
}

data class IrButton(val name: String, val signal: IrSignal)

data class IrRemote(val title: String, val buttons: List<IrButton>)

/** Tarama listesindeki bir kod: aile ya da cozulemeyen ham set. */
sealed interface CodeRef {
    data class Family(val index: Int) : CodeRef
    data class RawSet(val index: Int) : CodeRef

    companion object {
        fun of(v: Int): CodeRef = if (v and 0x8000 != 0) RawSet(v and 0x7FFF) else Family(v)
    }
}

data class Brand(val id: Int, val name: String, val codeCount: Int, val fileCount: Int)
