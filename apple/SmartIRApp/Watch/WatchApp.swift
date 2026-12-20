// Deneme: Apple Watch'tan Flipper'a dogrudan BLE baglantisi (iPhone aracisiz).
import SmartIRKit
import SwiftUI

@main
struct SmartIRWatchApp: App {
    var body: some Scene { WindowGroup { DenemeView() } }
}

@MainActor
final class WatchModel: ObservableObject {
    let link = FlipperLink()
    @Published var durum = "Bağlı değil"
    @Published var gunluk: [String] = []
    @Published var mesgul = false
    @Published var bagli = false

    init() {
        link.onLog = { [weak self] s in Task { @MainActor in self?.yaz(s) } }
        link.onDisconnect = { [weak self] in Task { @MainActor in self?.bagli = false; self?.durum = "Koptu" } }
    }

    func yaz(_ s: String) {
        gunluk.insert(s, at: 0)
        if gunluk.count > 30 { gunluk.removeLast() }
    }

    func baglan() async {
        mesgul = true; defer { mesgul = false }
        durum = "Aranıyor…"
        let t0 = Date()
        do {
            try await link.connect(timeout: 20)
            let h = try await link.hello()
            bagli = true
            durum = "\(h.deviceName) · v\(h.protocolVersion)"
            yaz(String(format: "bağlandı %.1f sn", Date().timeIntervalSince(t0)))
        } catch {
            durum = "Hata"
            yaz("✗ \(error)")
        }
    }

    func gonder(_ ad: String, _ p: String, _ a: UInt32, _ c: UInt32) async {
        mesgul = true; defer { mesgul = false }
        let t0 = Date()
        do {
            try await link.send(protocolName: p, address: a, command: c)
            yaz(String(format: "✓ %@ %.0f ms", ad, Date().timeIntervalSince(t0) * 1000))
            WKInterfaceDeviceHaptic.basari()
        } catch {
            yaz("✗ \(ad): \(error)")
        }
    }
}

import WatchKit
enum WKInterfaceDeviceHaptic {
    static func basari() { WKInterfaceDevice.current().play(.click) }
}

struct DenemeView: View {
    @StateObject private var m = WatchModel()

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(m.durum).font(.footnote).foregroundStyle(m.bagli ? .green : .secondary)
                if !m.bagli {
                    Button(m.mesgul ? "Aranıyor…" : "Flipper'a bağlan") { Task { await m.baglan() } }
                        .tint(.orange).disabled(m.mesgul)
                } else {
                    // LG/Vizio TV: NEC adres 0x04
                    Button { Task { await m.gonder("Power", "NEC", 0x04, 0x08) } } label: {
                        Label("Power", systemImage: "power")
                    }.tint(.red)
                    HStack {
                        Button("Ses −") { Task { await m.gonder("Ses−", "NEC", 0x04, 0x03) } }
                        Button("Ses +") { Task { await m.gonder("Ses+", "NEC", 0x04, 0x02) } }
                    }
                    Button("Ping") { Task {
                        let t0 = Date()
                        do { try await m.link.ping(); m.yaz(String(format: "ping %.0f ms", Date().timeIntervalSince(t0) * 1000)) }
                        catch { m.yaz("✗ ping: \(error)") }
                    } }
                }
                Divider()
                ForEach(Array(m.gunluk.enumerated()), id: \.offset) { _, s in
                    Text(s).font(.system(size: 11, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
