import Foundation
import SmartIRKit
import SwiftUI

/// Telefonun diline gore Turkce / Ingilizce metin
let turkce = Locale.preferredLanguages.first?.hasPrefix("tr") ?? false

/// Yalniz hata ayiklama derlemesi: App Store ekran goruntuleri icin demo baglantisi
/// gercek baglanti gibi gorunur (-screenshots acilis argumani).
#if DEBUG
let screenshotMode = ProcessInfo.processInfo.arguments.contains("-screenshots")
#else
let screenshotMode = false
#endif
func T(_ en: String, _ tr: String) -> String { turkce ? tr : en }

// MARK: - Baglanti soyutlamasi (simulatorde sahte baglanti)

protocol IrLink: AnyObject {
    var deviceName: String? { get }
    var onEvent: (@Sendable (IrEvent) -> Void)? { get set }
    var onDisconnect: (@Sendable () -> Void)? { get set }
    func connect(timeout: TimeInterval) async throws
    func hello() async throws -> HelloInfo
    func send(_ signal: IrSignal) async throws
    func listen(_ on: Bool) async throws
    func writeFile(name: String, contents: Data, favorite: Bool) async throws -> String
    func dbInfo() async throws -> [DbFileInfo]
    func downloadDatabase(_ info: DbFileInfo, progress: (@Sendable (Double) -> Void)?) async throws -> Data
    func disconnect()
}

extension FlipperLink: IrLink {}

/// Demo modu (ve simulator): Flipper olmadan arayuzu denemek icin sahte baglanti.
/// Sinyal gondermez; Flipper'i olmayanlar ve App Store incelemesi icin.
final class MockLink: IrLink {
    var deviceName: String? = screenshotMode ? "Flipper Zero" : "SmartIR Demo"
    var onEvent: (@Sendable (IrEvent) -> Void)?
    var onDisconnect: (@Sendable () -> Void)?
    func connect(timeout: TimeInterval) async throws { try await Task.sleep(nanoseconds: 700_000_000) }
    func hello() async throws -> HelloInfo {
        HelloInfo(protocolVersion: 2, maxPayload: 480, appVersion: "demo", deviceName: "Demo")
    }
    func send(_ signal: IrSignal) async throws { try await Task.sleep(nanoseconds: 120_000_000) }
    func listen(_ on: Bool) async throws {
        guard on else { return }
        let cb = onEvent
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            cb?(IrEvent(decoded: true, protocolName: "NEC", address: 4, command: 8, rawCount: 0))
        }
    }
    func writeFile(name: String, contents: Data, favorite: Bool) async throws -> String {
        try await Task.sleep(nanoseconds: 300_000_000)
        return name
    }
    func dbInfo() async throws -> [DbFileInfo] { [] }
    func downloadDatabase(_ info: DbFileInfo, progress: (@Sendable (Double) -> Void)?) async throws -> Data {
        throw LinkError.notConnected
    }
    func disconnect() {}
}

// MARK: - Gorunum metinleri

extension DeviceCategory {
    var title: String {
        switch self {
        case .tv: return "TV"
        case .audio: return T("Audio", "Ses sistemi")
        case .projector: return T("Projector", "Projeksiyon")
        case .setTopBox: return T("Set-top box", "Uydu / Kablo")
        }
    }
    var symbol: String {
        switch self {
        case .tv: return "tv"
        case .audio: return "hifispeaker.2.fill"
        case .projector: return "videoprojector.fill"
        case .setTopBox: return "antenna.radiowaves.left.and.right"
        }
    }
}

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

/// Telefonda saklanan favori kumanda: butun tuslar dahil, veritabanindan bagimsiz
struct FavoriteRemote: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var category: String
    var remote: IrRemote
    var created = Date()

    static func == (a: FavoriteRemote, b: FavoriteRemote) -> Bool { a.id == b.id && a.name == b.name }
}

enum LinkState: Equatable {
    case disconnected, connecting, connected(String), failed(String)
}

/// Hata metnini kullaniciya anlasilir cumleye cevirir
func friendly(_ error: Error) -> String {
    if let e = error as? LinkError {
        switch e {
        case .bluetoothUnavailable(let s) where s == "unauthorized":
            return T("Bluetooth permission is off. Allow it in Settings.", "Bluetooth izni kapalı. Ayarlar'dan izin ver.")
        case .bluetoothUnavailable:
            return T("Bluetooth is off.", "Bluetooth kapalı.")
        case .notFound, .timeout:
            return T("Flipper not found. On the Flipper open Smart IR Remote → Phone link.",
                     "Flipper bulunamadı. Flipper'da Smart IR Remote → Telefon bağlantısı'nı aç.")
        case .notConnected:
            return T("Connection lost.", "Bağlantı koptu.")
        case .status(_, let c):
            return T("Flipper rejected the command (code \(c)).", "Flipper komutu reddetti (kod \(c)).")
        case .badResponse:
            return T("Unexpected reply from the Flipper.", "Flipper'dan beklenmeyen cevap.")
        }
    }
    return error.localizedDescription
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
        loadFavorites()
        #if !targetEnvironment(simulator)
        if demoSaved { link = MockLink(); demoMode = true }
        #endif
        wireLink()
    }

    private func wireLink() {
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
    }

    private func storeFavorites() {
        if let d = try? JSONEncoder().encode(favorites) { try? d.write(to: favoritesURL, options: .atomic) }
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
