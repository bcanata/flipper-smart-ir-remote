import SmartIRKit
import SwiftUI

@main
struct SmartIRApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            ContentView().environmentObject(model)
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationStack {
            List {
                Section { ConnectionCard() }
                Section(T("Device", "Cihaz")) {
                    Picker(T("Device", "Cihaz"), selection: $model.category) {
                        ForEach(DeviceCategory.allCases) { c in
                            Label(c.title, systemImage: c.symbol).tag(c)
                        }
                    }
                    .pickerStyle(.menu)
                }
                if let db = model.database {
                    Section {
                        NavigationLink {
                            ScanView(title: T("Scan", "Tara"), source: .all)
                        } label: {
                            Label(T("Scan all codes", "Tüm kodları tara"), systemImage: "dot.radiowaves.right")
                        }
                        NavigationLink {
                            BrandListView()
                        } label: {
                            Label(T("Brands", "Markalar") + " (\(db.brands.count))", systemImage: "list.bullet")
                        }
                        NavigationLink {
                            IdentifyView()
                        } label: {
                            Label(T("Identify from a remote", "Kumandadan tanı"), systemImage: "wave.3.left")
                        }
                    }
                }
            }
            .navigationTitle("Smart IR")
            .overlay(alignment: .bottom) { ToastView() }
        }
    }
}

struct ConnectionCard: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title2).foregroundStyle(color).frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            switch model.linkState {
            case .connecting:
                ProgressView()
            case .connected:
                Button(T("Disconnect", "Kes")) { model.disconnect() }.buttonStyle(.bordered)
            default:
                Button(T("Connect", "Bağlan")) { Task { await model.connect() } }.buttonStyle(.borderedProminent)
            }
        }
    }
    var title: String {
        switch model.linkState {
        case .connected(let n): return n
        case .connecting: return T("Connecting…", "Bağlanıyor…")
        default: return T("Flipper not connected", "Flipper bağlı değil")
        }
    }
    var subtitle: String {
        switch model.linkState {
        case .failed(let e): return e
        case .connected: return T("Ready", "Hazır")
        default: return T("On the Flipper: Smart IR Remote → Phone link", "Flipper'da: Smart IR Remote → Telefon bağlantısı")
        }
    }
    var icon: String { model.isConnected ? "dot.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash" }
    var color: Color { model.isConnected ? .green : .secondary }
}

struct ToastView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        if let t = model.toast {
            Text(t)
                .font(.callout)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.thinMaterial, in: Capsule())
                .padding(.bottom, 24)
                .onTapGesture { model.toast = nil }
                .task(id: t) {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    if model.toast == t { model.toast = nil }
                }
        }
    }
}
