package dev.canata.smartir.link

import dev.canata.smartir.core.DbFileInfo
import dev.canata.smartir.core.HelloInfo
import dev.canata.smartir.core.IrEvent
import dev.canata.smartir.core.IrSignal
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

enum class LinkError {
    NO_BLUETOOTH, BLUETOOTH_OFF, NO_PERMISSION, LOCATION_OFF, NOT_FOUND, NOT_CONNECTED, TIMEOUT,
    PAIRING, NOT_APPROVED, REJECTED, BAD_RESPONSE, UNSUPPORTED,
}

class LinkException(val error: LinkError, val code: Int = 0) : Exception("$error $code")

/** Flipper baglantisi; demo modunda yerine [DemoLink] gecer. */
interface IrLink {
    val deviceName: String?
    var onEvent: (IrEvent) -> Unit
    var onDisconnect: () -> Unit
    var onApprovalPending: (Boolean) -> Unit
    suspend fun connect()
    suspend fun hello(): HelloInfo
    suspend fun send(s: IrSignal)
    suspend fun listen(on: Boolean)
    /** Flipper'in kullandigi gercek ad doner (ad varsa _2 gibi ek alir). */
    suspend fun writeFile(name: String, contents: ByteArray, favorite: Boolean): String
    suspend fun dbInfo(): List<DbFileInfo>
    /** Boyut ya da saglama tutmazsa hata verir. */
    suspend fun downloadDatabase(info: DbFileInfo, progress: (Float) -> Unit): ByteArray
    fun disconnect()
}

/** Flipper olmadan arayuzu denemek icin; hicbir sinyal gondermez. */
class DemoLink(private val scope: CoroutineScope) : IrLink {
    override val deviceName = "SmartIR Demo"
    override var onEvent: (IrEvent) -> Unit = {}
    override var onDisconnect: () -> Unit = {}
    override var onApprovalPending: (Boolean) -> Unit = {}
    private var fake: Job? = null

    override suspend fun connect() = delay(500)
    override suspend fun hello() = HelloInfo(3, "demo", "Demo", HelloInfo.Approval.APPROVED, null)
    override suspend fun send(s: IrSignal) = delay(120)
    override suspend fun listen(on: Boolean) {
        fake?.cancel()
        if (on) fake = scope.launch {
            delay(2000)
            onEvent(IrEvent(IrSignal.Parsed("NEC", 4, 8), 0))
        }
    }
    override suspend fun writeFile(name: String, contents: ByteArray, favorite: Boolean): String {
        delay(300)
        return name
    }
    override suspend fun dbInfo() = emptyList<DbFileInfo>()
    override suspend fun downloadDatabase(info: DbFileInfo, progress: (Float) -> Unit) =
        throw LinkException(LinkError.UNSUPPORTED)
    override fun disconnect() { fake?.cancel() }
}
