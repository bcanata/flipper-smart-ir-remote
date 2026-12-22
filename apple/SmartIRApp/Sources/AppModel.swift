import Foundation
import SmartIRKit
import SwiftUI


// MARK: - Gorunum metinleri

extension TestKey {
    var title: String {
        switch self {
        case .power: return "Power"
        case .mute: return "Mute"
        case .volumeUp: return T("Vol +", "Ses +")
        }
    }
    var hint: String { self == .power ? T("Device off", "Cihaz kapalıyken") : T("Device on", "Cihaz açıkken") }
    var symbol: String {
        switch self {
        case .power: return "power"
        case .mute: return "speaker.slash.fill"
        case .volumeUp: return "speaker.plus.fill"
        }
    }
}

enum LinkState: Equatable {
    case disconnected, connecting, connected(String), failed(String)
}

@MainActor
final class AppModel: ObservableObject {
    @AppStorage("kategori") private var savedCategory = DeviceCategory.tv.rawValue
    @Published var category: DeviceCategory = .tv {
        didSet { savedCategory = category.rawValue; loadDatabase() }
    }
    @Published private(set) var database: IrDatabase?
    @Published private(set) var linkState: LinkState = .disconnected
    @Published var toast: String?
    @Published private(set) var lastEvent: IrEvent?
    @Published private(set) var favorites: [FavoriteRemote] = []
    @AppStorage("onboarded") var onboarded = false
    @AppStorage("demo") private var demoSaved = false
    @Published private(set) var demoMode = false
    /// Flipper uygulamasinin protokol surumu (bagliyken)
    @Published private(set) var flipperProtocol: UInt8?
    /// Flipper'da paketteki surumden farkli (genisletilmis) veritabani olan kategoriler
    @Published private(set) var extended: [DeviceCategory: DbFileInfo] = [:]
    @Published private(set) var usingExtended: Set<DeviceCategory> = []
    @Published private(set) var downloadProgress: Double?

    /// Flipper uygulamasindaki kategori sirasi (kat_dosya)
    static let flipperOrder: [DeviceCategory] = [.tv, .audio, .projector, .setTopBox]
    /// Bu surumun okuyabildigi .uir bicimi
    static let supportedFormat: UInt16 = 4
    /// Veritabani indirmek icin gereken en dusuk protokol
    static let dbProtocol: UInt8 = 2
    static let releasesURL = URL(string: "https://github.com/bcanata/flipper-smart-ir-remote/releases/latest")!
    static let privacyURL = URL(string: "https://smartir.canata.dev/privacy")!
    static let supportURL = URL(string: "https://smartir.canata.dev/support")!

    private(set) var link: IrLink

    init() {
        #if targetEnvironment(simulator)
        link = MockLink()
        demoMode = true
        #else
        link = FlipperLink()
        #endif
        category = DeviceCategory(rawValue: savedCategory) ?? .tv
        loadDatabase()
        FavoriteSync.shared.start()
        loadFavorites()
        #if !targetEnvironment(simulator)
        if demoSaved { link = MockLink(); demoMode = true }
        #endif
        wireLink()
    }

    /// Flipper ekraninda "Yeni cihaz" izni bekleniyor
    @Published private(set) var awaitingApproval = false
    private var resumeOnActive = false

    private func wireLink() {
        (link as? FlipperLink)?.clientName = "iPhone"
        link.onApprovalPending = { [weak self] b in Task { @MainActor in self?.awaitingApproval = b } }
        link.onDisconnect = { [weak self] in
            Task { @MainActor in
                guard let self, case .connected = self.linkState else { return }
                self.linkState = .disconnected
                self.flipperProtocol = nil
                self.extended = [:]
                self.toast = T("Flipper disconnected", "Flipper bağlantısı koptu")
            }
        }
        link.onEvent = { [weak self] e in Task { @MainActor in self?.lastEvent = e } }
    }

    /// Demo modunu acar/kapatir: sahte baglanti ile gercek Flipper arasinda gecer
    func setDemo(_ on: Bool) {
        #if !targetEnvironment(simulator)
        guard on != demoMode else { return }
        link.disconnect()
        linkState = .disconnected
        flipperProtocol = nil
        extended = [:]
        link = on ? MockLink() : FlipperLink()
        demoMode = on
        demoSaved = on
        wireLink()
        #endif
    }

    var isConnected: Bool { if case .connected = linkState { return true }; return false }

    // MARK: - Veritabani (paketteki + Flipper'dan indirilen genisletilmis)

    private func bundledURL(_ c: DeviceCategory) -> URL? {
        Bundle.main.url(forResource: c.rawValue, withExtension: "uir")
            ?? Bundle.main.url(forResource: c.rawValue, withExtension: "uir", subdirectory: "Databases")
    }

    private func cachedURL(_ c: DeviceCategory) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("db", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(c.fileName)
    }

    private var crcCache: [URL: UInt32] = [:]
    private func fileCRC(_ url: URL) -> UInt32? {
        if let c = crcCache[url] { return c }
        guard let d = try? Data(contentsOf: url) else { return nil }
        let c = crc32(d)
        crcCache[url] = c
        return c
    }

    func loadDatabase() {
        let cached = cachedURL(category)
        if FileManager.default.fileExists(atPath: cached.path),
           let db = try? IrDatabase(url: cached, category: category) {
            database = db
            usingExtended.insert(category)
            return
        }
        usingExtended.remove(category)
        guard let url = bundledURL(category) else { database = nil; toast = T("Database missing", "Veritabanı yok"); return }
        database = try? IrDatabase(url: url, category: category)
    }

    /// Flipper'daki veritabanlarini paketteki ve indirilmis olanlarla karsilastirir
    func refreshExtended() async {
        guard let v = flipperProtocol, v >= Self.dbProtocol else { extended = [:]; return }
        do {
            var yeni: [DeviceCategory: DbFileInfo] = [:]
            for info in try await link.dbInfo() {
                guard Int(info.category) < Self.flipperOrder.count, info.size > 0,
                      info.format == Self.supportedFormat else { continue }
                let c = Self.flipperOrder[Int(info.category)]
                let cached = cachedURL(c)
                if FileManager.default.fileExists(atPath: cached.path), fileCRC(cached) == info.crc32 { continue }
                if let b = bundledURL(c), fileCRC(b) == info.crc32 { continue }
                yeni[c] = info
            }
            extended = yeni
        } catch {
            extended = [:]
        }
    }

    /// Secili kategorinin genisletilmis veritabanini Flipper'dan indirir
    func downloadExtended() async {
        guard let info = extended[category], downloadProgress == nil else { return }
        let c = category
        downloadProgress = 0
        defer { downloadProgress = nil }
        do {
            let data = try await link.downloadDatabase(info) { p in
                Task { @MainActor [weak self] in if self?.downloadProgress != nil { self?.downloadProgress = p } }
            }
            _ = try IrDatabase(data: data, category: c)  // acilamiyorsa kaydetme
            let url = cachedURL(c)
            try data.write(to: url, options: .atomic)
            crcCache[url] = info.crc32
            extended[c] = nil
            if c == category { loadDatabase() }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            toast = T("Extended codes installed", "Genişletilmiş kodlar yüklendi")
        } catch {
            toast = friendly(error)
        }
    }

    /// Indirilen veritabanini silip paketteki surume doner
    func removeExtended(_ c: DeviceCategory) {
        let url = cachedURL(c)
        try? FileManager.default.removeItem(at: url)
        crcCache[url] = nil
        usingExtended.remove(c)
        if c == category { loadDatabase() }
        Task { await refreshExtended() }
    }

    func connect(quiet: Bool = false) async {
        guard linkState != .connecting, !isConnected else { return }
        linkState = .connecting
        do {
            try await link.connect(timeout: quiet ? 8 : 15)
            let h = try await link.hello()
            flipperProtocol = h.protocolVersion
            linkState = .connected(link.deviceName ?? h.deviceName)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            await refreshExtended()
        } catch {
            link.disconnect()
            linkState = quiet ? .disconnected : .failed(friendly(error))
        }
    }

    /// Flipper tek baglanti kabul eder: arka plandayken birak ki Apple Watch baglanabilsin
    func enterBackground() {
        guard isConnected, downloadProgress == nil else { return }
        resumeOnActive = true
        disconnect()
    }

    func becomeActive() async {
        guard resumeOnActive else { return }
        resumeOnActive = false
        await connect(quiet: true)
    }

    func disconnect() {
        link.disconnect()
        linkState = .disconnected
        flipperProtocol = nil
        extended = [:]
    }

    /// Flipper uygulamasi eski: temel komutlar calisir, veritabani indirme calismaz
    var flipperAppOutdated: Bool {
        guard isConnected, !demoMode, let v = flipperProtocol else { return false }
        return v < Self.dbProtocol
    }

    @discardableResult
    func send(_ s: IrSignal) async -> Bool {
        guard downloadProgress == nil else {
            toast = T("Wait until the download finishes", "İndirme bitene kadar bekle")
            return false
        }
        guard isConnected else { toast = T("Connect to your Flipper first", "Önce Flipper'a bağlan"); return false }
        do {
            try await link.send(s)
            return true
        } catch {
            toast = friendly(error)
            return false
        }
    }

    func listen(_ on: Bool) async {
        lastEvent = nil
        guard isConnected else { return }
        do { try await link.listen(on) } catch { toast = friendly(error) }
    }

    func save(_ remote: IrRemote, as name: String, flipperFavorite: Bool) async {
        let safe = IrFile.safeName(name)
        guard !safe.isEmpty else { toast = T("Invalid name", "Geçersiz ad"); return }
        do {
            let ad = try await link.writeFile(name: safe, contents: Data(IrFile.text(for: remote).utf8),
                                              favorite: flipperFavorite)
            toast = (flipperFavorite ? T("Saved to Flipper favorites: ", "Flipper favorilerine kaydedildi: ")
                                     : T("Saved: ", "Kaydedildi: ")) + "\(ad).ir"
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            toast = friendly(error)
        }
    }

    // MARK: - Favoriler (telefonda)

    private var favoritesURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("favorites.json")
    }

    private func loadFavorites() {
        guard let d = try? Data(contentsOf: favoritesURL),
              let f = try? JSONDecoder().decode([FavoriteRemote].self, from: d) else { return }
        favorites = f
        FavoriteSync.shared.send(f)
    }

    private func storeFavorites() {
        if let d = try? JSONEncoder().encode(favorites) { try? d.write(to: favoritesURL, options: .atomic) }
        FavoriteSync.shared.send(favorites)
    }

    func favorite(for remote: IrRemote) -> FavoriteRemote? {
        favorites.first { $0.remote.title == remote.title && $0.remote.buttons.count == remote.buttons.count }
    }

    func addFavorite(_ remote: IrRemote, name: String) {
        guard favorite(for: remote) == nil else { return }
        let ad = name.trimmingCharacters(in: .whitespaces)
        favorites.insert(FavoriteRemote(name: ad.isEmpty ? remote.title : ad, category: category.rawValue, remote: remote), at: 0)
        storeFavorites()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        toast = T("Added to favorites", "Favorilere eklendi")
    }

    func removeFavorite(_ f: FavoriteRemote) {
        favorites.removeAll { $0.id == f.id }
        storeFavorites()
    }

    func renameFavorite(_ f: FavoriteRemote, to name: String) {
        guard let i = favorites.firstIndex(where: { $0.id == f.id }), !name.isEmpty else { return }
        favorites[i].name = name
        storeFavorites()
    }
}
