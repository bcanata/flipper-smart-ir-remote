package dev.canata.smartir.core

import java.io.File

/** Uygulamaya giren veritabanlari (iPhone uygulamasiyla ortak) */
object TestDb {
    private val dir = File("../../apple/SmartIRApp/Databases")
    val all: Map<DeviceCategory, IrDatabase> by lazy {
        DeviceCategory.entries.associateWith { IrDatabase(File(dir, it.fileName).readBytes()) }
    }
    val tv get() = all.getValue(DeviceCategory.TV)
}
