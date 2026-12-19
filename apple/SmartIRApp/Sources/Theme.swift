import SmartIRKit
import SwiftUI

/// Flipper turuncusu
extension Color {
    static let flipper = Color(red: 1.0, green: 0.51, blue: 0.0)
}

// MARK: - Kumanda tusu stili

struct KeyStyle: ButtonStyle {
    enum Shape { case circle, capsule, rounded }
    var shape: Shape = .rounded
    var tint: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(tint == nil ? Color.primary : Color.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                let fill = tint.map { AnyShapeStyle($0.gradient) } ?? AnyShapeStyle(Color(.secondarySystemBackground))
                switch shape {
                case .circle: Circle().fill(fill)
                case .capsule: Capsule().fill(fill)
                case .rounded: RoundedRectangle(cornerRadius: 16, style: .continuous).fill(fill)
                }
            }
            .overlay {
                if pressed {
                    switch shape {
                    case .circle: Circle().fill(Color.flipper.opacity(0.25))
                    case .capsule: Capsule().fill(Color.flipper.opacity(0.25))
                    case .rounded: RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.flipper.opacity(0.25))
                    }
                }
            }
            .shadow(color: .black.opacity(pressed ? 0 : 0.08), radius: 3, y: 2)
            .scaleEffect(pressed ? 0.94 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: pressed)
    }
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

// MARK: - Baglanti durumu (her ekranda arac cubugunda)

struct ConnectionPill: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        Button {
            if !model.isConnected { Task { await model.connect() } }
        } label: {
            HStack(spacing: 6) {
                if model.linkState == .connecting {
                    ProgressView().controlSize(.mini)
                } else {
                    Circle().fill(model.isConnected ? Color.green : Color.red.opacity(0.8)).frame(width: 8, height: 8)
                }
                Text(model.isConnected ? "Flipper" : T("Connect", "Bağlan")).font(.footnote.weight(.semibold))
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.thinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.isConnected ? T("Flipper connected", "Flipper bağlı") : T("Connect to Flipper", "Flipper'a bağlan"))
    }
}

/// Bagli degilken ekranin ustunde gosterilen uyari
struct ConnectBanner: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if !model.isConnected {
            HStack(spacing: 10) {
                Image(systemName: "antenna.radiowaves.left.and.right.slash").foregroundStyle(Color.flipper)
                Text(T("Flipper not connected", "Flipper bağlı değil")).font(.subheadline.weight(.medium))
                Spacer()
                Button(T("Connect", "Bağlan")) { Task { await model.connect() } }
                    .buttonStyle(.borderedProminent).tint(.flipper).controlSize(.small)
                    .disabled(model.linkState == .connecting)
            }
            .padding(12)
            .background(Color.flipper.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

struct ToastView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if let t = model.toast {
            Text(t)
                .font(.callout.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(radius: 8, y: 4)
                .padding(.horizontal, 24).padding(.bottom, 30)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onTapGesture { model.toast = nil }
                .task(id: t) {
                    try? await Task.sleep(nanoseconds: 3_500_000_000)
                    if model.toast == t { withAnimation { model.toast = nil } }
                }
        }
    }
}
