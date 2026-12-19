import Foundation
import SmartIRKit
import SwiftUI

/// Telefonun diline gore Turkce / Ingilizce metin
let turkce = Locale.preferredLanguages.first?.hasPrefix("tr") ?? false
func T(_ en: String, _ tr: String) -> String { turkce ? tr : en }

extension DeviceCategory {
    var title: String {
        switch self {
        case .tv: return "TV"
        case .audio: return T("Audio", "Ses sistemi")
        case .projector: return T("Projector", "Projeksiyon")
        case .setTopBox: return T("Set-top box", "Uydu/Kablo")
        }
    }
    var symbol: String {
        switch self {
        case .tv: return "tv"
        case .audio: return "hifispeaker.2"
        case .projector: return "videoprojector"
        case .setTopBox: return "antenna.radiowaves.left.and.right"
        }
    }
}

extension TestKey {
    var title: String {
        switch self {
        case .power: return "Power"
        case .mute: return "Mute"
        case .volumeUp: return T("Vol+", "Ses+")
        }
    }
    var hint: String { self == .power ? T("device off", "cihaz kapalıyken") : T("device on", "cihaz açıkken") }
    var symbol: String {
        switch self {
        case .power: return "power"
        case .mute: return "speaker.slash"
        case .volumeUp: return "speaker.plus"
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

    let link = FlipperLink()

    init() {
        category = DeviceCategory(rawValue: savedCategory) ?? .tv
        loadDatabase()
        link.onDisconnect = { [weak self] in
            Task { @MainActor in
                if case .connected = self?.linkState { self?.linkState = .disconnected }
            }
        }
        link.onEvent = { [weak self] e in Task { @MainActor in self?.lastEvent = e } }
    }

    var isConnected: Bool { if case .connected = linkState { return true }; return false }

    func loadDatabase() {
        guard let url = Bundle.main.url(forResource: category.rawValue, withExtension: "uir")
            ?? Bundle.main.url(forResource: category.rawValue, withExtension: "uir", subdirectory: "files")
        else { database = nil; toast = T("Database missing", "Veritabanı yok"); return }
        database = try? IrDatabase(url: url, category: category)
    }

    func connect() async {
        linkState = .connecting
        do {
            try await link.connect()
            let h = try await link.hello()
            linkState = .connected(link.deviceName ?? h.deviceName)
        } catch {
            link.disconnect()
            linkState = .failed(String(describing: error))
        }
    }

    func disconnect() {
        link.disconnect()
        linkState = .disconnected
    }

    @discardableResult
    func send(_ s: IrSignal) async -> Bool {
        guard isConnected else { toast = T("Connect to your Flipper first", "Önce Flipper'a bağlan"); return false }
        do {
            try await link.send(s)
            return true
        } catch {
            toast = String(describing: error)
            return false
        }
    }

    func listen(_ on: Bool) async {
        lastEvent = nil
        guard isConnected else { return }
        do { try await link.listen(on) } catch { toast = String(describing: error) }
    }

    func save(_ remote: IrRemote, as name: String) async {
        let safe = IrFile.safeName(name)
        guard !safe.isEmpty else { toast = T("Invalid name", "Geçersiz ad"); return }
        do {
            try await link.writeFile(name: safe, contents: Data(IrFile.text(for: remote).utf8))
            toast = T("Saved to Flipper: ", "Flipper'a kaydedildi: ") + "/ext/infrared/\(safe).ir"
        } catch {
            toast = String(describing: error)
        }
    }
}
