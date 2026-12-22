// iPhone ve Apple Watch uygulamalarinin ortak parcalari
import CoreBluetooth
import Foundation
import SmartIRKit
import SwiftUI

/// Telefonun diline gore Turkce / Ingilizce metin
let turkce = Locale.preferredLanguages.first?.hasPrefix("tr") ?? false
func T(_ en: String, _ tr: String) -> String { turkce ? tr : en }

/// Yalniz hata ayiklama derlemesi: App Store ekran goruntuleri icin demo baglantisi
/// gercek baglanti gibi gorunur (-screenshots acilis argumani).
#if DEBUG
let screenshotMode = ProcessInfo.processInfo.arguments.contains("-screenshots")
#else
let screenshotMode = false
#endif

/// Flipper turuncusu
extension Color {
    static let flipper = Color(red: 1.0, green: 0.51, blue: 0.0)
}

// MARK: - Baglanti soyutlamasi (simulatorde sahte baglanti)

protocol IrLink: AnyObject {
    var deviceName: String? { get }
    var onEvent: (@Sendable (IrEvent) -> Void)? { get set }
    var onDisconnect: (@Sendable () -> Void)? { get set }
    var onApprovalPending: (@Sendable (Bool) -> Void)? { get set }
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
    var onApprovalPending: (@Sendable (Bool) -> Void)?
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

/// Telefonda saklanan favori kumanda: butun tuslar dahil, veritabanindan bagimsiz
struct FavoriteRemote: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var category: String
    var remote: IrRemote
    var created = Date()
    var modified: Date?  // yeniden adlandirma
    var stamp: Date { modified ?? created }

    static func == (a: FavoriteRemote, b: FavoriteRemote) -> Bool { a.id == b.id && a.name == b.name }
}

// MARK: - Tus adlari -> simge ve etiket

struct KeyInfo {
    let symbol: String
    let label: String
}

enum Keys {
    static func info(_ name: String) -> KeyInfo {
        switch name {
        case "Power": return KeyInfo(symbol: "power", label: "Power")
        case "Power_on": return KeyInfo(symbol: "power.circle.fill", label: T("On", "Aç"))
        case "Power_off": return KeyInfo(symbol: "power.circle", label: T("Off", "Kapat"))
        case "Mute": return KeyInfo(symbol: "speaker.slash.fill", label: T("Mute", "Sessiz"))
        case "Vol_up": return KeyInfo(symbol: "plus", label: T("Vol", "Ses"))
        case "Vol_dn": return KeyInfo(symbol: "minus", label: T("Vol", "Ses"))
        case "Ch_next": return KeyInfo(symbol: "chevron.up", label: "CH")
        case "Ch_prev": return KeyInfo(symbol: "chevron.down", label: "CH")
        case "Up": return KeyInfo(symbol: "chevron.up", label: "")
        case "Down": return KeyInfo(symbol: "chevron.down", label: "")
        case "Left": return KeyInfo(symbol: "chevron.left", label: "")
        case "Right": return KeyInfo(symbol: "chevron.right", label: "")
        case "Ok": return KeyInfo(symbol: "", label: "OK")
        case "Menu": return KeyInfo(symbol: "line.3.horizontal", label: T("Menu", "Menü"))
        case "Back": return KeyInfo(symbol: "arrow.uturn.backward", label: T("Back", "Geri"))
        case "Exit": return KeyInfo(symbol: "xmark", label: T("Exit", "Çıkış"))
        case "Home": return KeyInfo(symbol: "house.fill", label: T("Home", "Ana"))
        case "Source": return KeyInfo(symbol: "rectangle.on.rectangle", label: T("Source", "Kaynak"))
        case "Info": return KeyInfo(symbol: "info.circle", label: T("Info", "Bilgi"))
        case "Guide": return KeyInfo(symbol: "list.bullet.rectangle", label: T("Guide", "Rehber"))
        case "Text": return KeyInfo(symbol: "text.alignleft", label: "Text")
        case "Sleep": return KeyInfo(symbol: "moon.zzz.fill", label: T("Sleep", "Uyku"))
        case "Play": return KeyInfo(symbol: "play.fill", label: "")
        case "Pause": return KeyInfo(symbol: "pause.fill", label: "")
        case "Stop": return KeyInfo(symbol: "stop.fill", label: "")
        case "Rewind": return KeyInfo(symbol: "backward.fill", label: "")
        case "Forward": return KeyInfo(symbol: "forward.fill", label: "")
        case "Netflix": return KeyInfo(symbol: "", label: "NETFLIX")
        case "Youtube": return KeyInfo(symbol: "play.rectangle.fill", label: "YouTube")
        default: return KeyInfo(symbol: "", label: name)
        }
    }
}

/// Hata metnini kullaniciya anlasilir cumleye cevirir
func friendly(_ error: Error) -> String {
    if let e = error as? CBError, e.code == .peerRemovedPairingInformation || e.code == .encryptionTimedOut {
        return T("Pairing is out of date. In Settings → Bluetooth forget “SmartIR”, then connect again.",
                 "Eşleşme eskimiş. Ayarlar → Bluetooth'ta “SmartIR” kaydını unutup yeniden bağlan.")
    }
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
        case .notApproved:
            return T("Not allowed on the Flipper. Connect again and press Allow.",
                     "Flipper'da izin verilmedi. Yeniden bağlanıp İzin ver'e bas.")
        case .badResponse:
            return T("Unexpected reply from the Flipper.", "Flipper'dan beklenmeyen cevap.")
        }
    }
    return error.localizedDescription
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
