package dev.canata.smartir

import android.app.Application
import android.content.Context
import android.util.Log
import androidx.annotation.StringRes
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.edit
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import dev.canata.smartir.core.Brand
import dev.canata.smartir.core.CodeRef
import dev.canata.smartir.core.DbFileInfo
import dev.canata.smartir.core.DbFiles
import dev.canata.smartir.core.DeviceCategory
import dev.canata.smartir.core.Favorite
import dev.canata.smartir.core.FavoritesJson
import dev.canata.smartir.core.IrDatabase
import dev.canata.smartir.core.IrEvent
import dev.canata.smartir.core.IrFile
import dev.canata.smartir.core.IrRemote
import dev.canata.smartir.core.IrSignal
import dev.canata.smartir.core.TestKey
import dev.canata.smartir.link.DemoLink
import dev.canata.smartir.link.FlipperLink
import dev.canata.smartir.link.IrLink
import dev.canata.smartir.link.LinkError
import dev.canata.smartir.link.LinkException
import dev.canata.smartir.link.PhoneIr
import java.io.File
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

sealed interface LinkState {
    data object Disconnected : LinkState
    data object Connecting : LinkState
    data class Connected(val name: String) : LinkState
    data class Failed(val message: Text) : LinkState
}

/** Dile gore ekranda cozulen metin */
class Text(@param:StringRes val id: Int, vararg val args: Any)

enum class Sender { PHONE, FLIPPER }

sealed interface Screen {
    data object Home : Screen
    data object Brands : Screen
    data class Scan(val brand: Brand?) : Screen
    data class SameCode(val codes: List<CodeRef>) : Screen
    data object Identify : Screen
    data class Remote(val remote: IrRemote, val suggestedName: String) : Screen
    data object Settings : Screen
}

class AppModel(app: Application) : AndroidViewModel(app) {
    private val prefs = app.getSharedPreferences("settings", Context.MODE_PRIVATE)
    private val favoritesFile = File(app.filesDir, "favorites.json")

    /** Indirilenler Flipper'dan yeniden alinabilir: yedege girmez */
    private val dbFiles = DbFiles(File(app.noBackupFilesDir, "db")) { c -> app.assets.open(c.fileName).use { it.readBytes() } }

    val phoneIr = PhoneIr(app)

    var onboarded by mutableStateOf(prefs.getBoolean("onboarded", false))
        private set
    var demo by mutableStateOf(prefs.getBoolean("demo", false))
        private set
    var sender by mutableStateOf(
        if (!phoneIr.available || prefs.getString("sender", null) == Sender.FLIPPER.name) Sender.FLIPPER else Sender.PHONE,
    )
        private set
    var category by mutableStateOf(DeviceCategory.of(prefs.getString("category", null)))
        private set
    /** Flipper'dan indirilmis surumu kullanilan kategoriler */
    var usingExtended by mutableStateOf(dbFiles.installed())
        private set
    /** Flipper'da paketteki surumden farkli veritabani olan kategoriler */
    var extended by mutableStateOf(emptyMap<DeviceCategory, DbFileInfo>())
        private set
    var downloadProgress by mutableStateOf<Float?>(null)
        private set
    /** Flipper uygulamasinin protokol surumu (bagliyken) */
    private var flipperProtocol by mutableStateOf<Int?>(null)
    val flipperOutdated get() = isConnected && !demo && (flipperProtocol ?: DB_PROTOCOL) < DB_PROTOCOL
    var database by mutableStateOf(open(category))
        private set
    var favorites by mutableStateOf(loadFavorites())
        private set
    var linkState by mutableStateOf<LinkState>(LinkState.Disconnected)
        private set
    var awaitingApproval by mutableStateOf(false)
        private set
    var lastEvent by mutableStateOf<IrEvent?>(null)
        private set
    var toast by mutableStateOf<Text?>(null)

    // ---- Gezinme

    val stack = mutableStateListOf<Screen>(Screen.Home)
    fun go(s: Screen) { stack += s }
    fun back() { if (stack.size > 1) stack.removeAt(stack.lastIndex) }

    fun openBrand(b: Brand) {
        // Tek kodu olan marka kumandayi dogrudan acar
        val codes = database.codes(b)
        if (codes.size == 1) go(Screen.Remote(database.remote(codes[0]), b.name)) else go(Screen.Scan(b))
    }

    // ---- Ayarlar

    fun finishOnboarding(s: Sender?, demoMode: Boolean = false) {
        s?.let { choose(it) }
        chooseDemo(demoMode)
        onboarded = true
        prefs.edit { putBoolean("onboarded", true) }
    }

    fun choose(s: Sender) {
        if (s == Sender.PHONE && !phoneIr.available) return
        sender = s
        prefs.edit { putString("sender", s.name) }
    }

    fun choose(c: DeviceCategory) {
        if (c == category) return
        category = c
        database = open(c)
        prefs.edit { putString("category", c.id) }
    }

    fun chooseDemo(on: Boolean) {
        if (on == demo) return
        disconnect()
        demo = on
        link = newLink()
        prefs.edit { putBoolean("demo", on) }
        if (on) connect()
    }

    private fun open(c: DeviceCategory): IrDatabase {
        val (db, ext) = dbFiles.open(c)
        usingExtended = if (ext) usingExtended + c else usingExtended - c
        return db
    }

    // ---- Genisletilmis veritabani

    private suspend fun refreshExtended() {
        if ((flipperProtocol ?: 0) < DB_PROTOCOL) { extended = emptyMap(); return }
        extended = try {
            val infos = link.dbInfo()
            withContext(Dispatchers.IO) { dbFiles.pending(infos) }
        } catch (e: LinkException) {
            Log.w("AppModel", "veritabani bilgisi: $e")
            emptyMap()
        }
    }

    /** Secili kategorinin genisletilmis veritabanini Flipper'dan indirir */
    fun downloadExtended() {
        val c = category
        val info = extended[c] ?: return
        if (downloadProgress != null) return
        downloadProgress = 0f
        viewModelScope.launch {
            try {
                val data = link.downloadDatabase(info) { downloadProgress = it }
                withContext(Dispatchers.IO) { dbFiles.install(c, data) }
                extended = extended - c
                usingExtended = usingExtended + c
                if (c == category) database = open(c)
                toast = Text(R.string.extended_installed)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w("AppModel", "indirme: $e")
                toast = message(e)
            } finally {
                downloadProgress = null
            }
        }
    }

    /** Indirileni silip paketteki surume doner */
    fun removeExtended(c: DeviceCategory) {
        dbFiles.remove(c)
        usingExtended = usingExtended - c
        if (c == category) database = open(c)
        if (isConnected) viewModelScope.launch { refreshExtended() }
    }

    // ---- Flipper baglantisi

    private var link: IrLink = newLink()
    private var connecting: Job? = null

    val isConnected get() = linkState is LinkState.Connected

    private fun newLink(): IrLink {
        val l = if (demo) DemoLink(viewModelScope) else FlipperLink(getApplication())
        fun ui(f: () -> Unit) { viewModelScope.launch { if (link === l) f() } }
        l.onEvent = { e -> ui { lastEvent = e } }
        l.onApprovalPending = { p -> ui { awaitingApproval = p } }
        l.onDisconnect = {
            ui {
                if (isConnected) {
                    linkState = LinkState.Disconnected
                    extended = emptyMap()
                    toast = Text(R.string.flipper_lost)
                }
            }
        }
        return l
    }

    /** Bluetooth izinleri once ConnectAction'da alinir. */
    fun connect(quiet: Boolean = false) {
        if (isConnected || connecting?.isActive == true) return
        linkState = LinkState.Connecting
        connecting = viewModelScope.launch {
            try {
                link.connect()
                val h = link.hello()
                flipperProtocol = h.protocolVersion
                linkState = LinkState.Connected(link.deviceName ?: h.deviceName)
                refreshExtended()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w("AppModel", "baglanti: $e")
                link.disconnect()
                linkState = if (quiet) LinkState.Disconnected else LinkState.Failed(message(e))
            }
        }
    }

    fun disconnect() {
        connecting?.cancel()
        connecting = null
        link.disconnect()
        awaitingApproval = false
        extended = emptyMap()
        linkState = LinkState.Disconnected
    }

    fun permissionDenied() { linkState = LinkState.Failed(Text(R.string.err_permission)) }

    /** Flipper tek baglanti kabul eder: arka plandayken baska cihaza birak */
    fun enterBackground() {
        if (!isConnected || demo || downloadProgress != null) return
        resume = true
        disconnect()
    }

    fun becomeActive() {
        if (demo && onboarded) return connect(quiet = true)
        if (resume) { resume = false; connect(quiet = true) }
    }

    // ---- Gonderme

    /** Secili gonderici simdi sinyal gonderebilir mi */
    val canSend get() = if (usesPhone) true else isConnected
    val usesPhone get() = !demo && sender == Sender.PHONE

    suspend fun send(s: IrSignal): Boolean {
        try {
            if (usesPhone) {
                if (!phoneIr.supports(s)) { toast = Text(R.string.freq_unsupported); return false }
                phoneIr.send(s)
            } else {
                if (downloadProgress != null) { toast = Text(R.string.wait_download); return false }
                if (!isConnected) { toast = Text(R.string.connect_first); return false }
                link.send(s)
            }
            return true
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w("AppModel", "gonderim: $e")
            toast = if (usesPhone) Text(R.string.ir_failed) else message(e)
            return false
        }
    }

    fun press(s: IrSignal) { viewModelScope.launch { send(s) } }

    /** Taranacak kodlar ve bu telefonun gonderemedigi icin atlananlarin sayisi */
    fun scanList(brand: Brand?, key: TestKey): Pair<List<CodeRef>, Int> {
        val all = if (brand == null) database.scanList(key, category.oneByOne) else database.scanList(brand, key, category.oneByOne)
        if (!usesPhone) return all to 0
        val ok = all.filter { c -> database.testSignal(c, key)?.let { phoneIr.supports(it) } == true }
        return ok to all.size - ok.size
    }

    // ---- Kumandadan okuma (yalniz Flipper)

    fun listen(on: Boolean) {
        lastEvent = null
        if (!isConnected) return
        viewModelScope.launch {
            try { link.listen(on) } catch (e: LinkException) { if (on) toast = message(e) }
        }
    }

    // ---- Kaydetme

    suspend fun saveToFlipper(r: IrRemote, name: String, favorite: Boolean) {
        val safe = IrFile.safeName(name)
        if (safe.isEmpty()) { toast = Text(R.string.invalid_name); return }
        toast = try {
            Text(R.string.saved_as, link.writeFile(safe, IrFile.text(r).toByteArray(), favorite))
        } catch (e: LinkException) {
            message(e)
        }
    }

    fun favoriteFor(r: IrRemote) = favorites.firstOrNull { it.remote == r }

    fun addFavorite(r: IrRemote, name: String) {
        if (favoriteFor(r) != null) return
        store(listOf(Favorite(name.trim().ifEmpty { r.title }, category, r)) + favorites)
        toast = Text(R.string.added_favorite)
    }

    fun removeFavorite(f: Favorite) = store(favorites.filter { it.id != f.id })

    fun renameFavorite(f: Favorite, name: String) {
        if (name.isBlank()) return
        store(favorites.map { if (it.id == f.id) it.copy(name = name.trim()) else it })
    }

    private fun store(l: List<Favorite>) {
        favorites = l
        val tmp = File(favoritesFile.path + ".tmp")
        tmp.writeText(FavoritesJson.write(l))
        tmp.renameTo(favoritesFile)
    }

    private fun loadFavorites(): List<Favorite> {
        if (!favoritesFile.exists()) return emptyList()
        return runCatching { FavoritesJson.read(favoritesFile.readText()) }.getOrElse {
            // Okunamayan dosyanin uzerine yazma: kenara al
            favoritesFile.renameTo(File(favoritesFile.path + ".bad"))
            emptyList()
        }
    }

    private fun message(e: Exception): Text = when ((e as? LinkException)?.error) {
        LinkError.NO_BLUETOOTH -> Text(R.string.err_no_bluetooth)
        LinkError.BLUETOOTH_OFF -> Text(R.string.err_bluetooth_off)
        LinkError.NO_PERMISSION -> Text(R.string.err_permission)
        LinkError.LOCATION_OFF -> Text(R.string.err_location)
        LinkError.NOT_FOUND -> Text(R.string.err_not_found)
        LinkError.NOT_CONNECTED -> Text(R.string.err_lost)
        LinkError.TIMEOUT -> Text(R.string.err_timeout)
        LinkError.PAIRING -> Text(R.string.err_pairing)
        LinkError.NOT_APPROVED -> Text(R.string.err_not_approved)
        LinkError.REJECTED -> Text(R.string.err_rejected, e.code)
        LinkError.UNSUPPORTED -> Text(R.string.freq_unsupported)
        LinkError.BAD_RESPONSE, null -> Text(R.string.err_bad_response)
    }

    override fun onCleared() = link.disconnect()

    private companion object {
        /** Geri tusuyla cikilinca model yenilenir ama surec yasar: donuste yine baglan */
        var resume = false

        /** Veritabani indirmek icin gereken en dusuk protokol */
        const val DB_PROTOCOL = 2
    }
}
