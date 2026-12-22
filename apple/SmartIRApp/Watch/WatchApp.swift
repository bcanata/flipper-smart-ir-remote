import SmartIRKit
import SwiftUI
import WatchKit

@main
struct SmartIRWatchApp: App {
    @StateObject private var model = WatchModel()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            FavoritesList().environmentObject(model).tint(.flipper)
                .onChange(of: phase) { _, p in model.phase(p) }
        }
    }
}

/// Saat Flipper'a dogrudan baglanir (iPhone'a gerek yok); kumandalar iPhone favorilerinden gelir.
@MainActor
final class WatchModel: ObservableObject {
    enum State: Equatable { case idle, connecting, approval, connected, failed(String) }
    @Published private(set) var state = State.idle
    @Published private(set) var favorites: [FavoriteRemote] = []

    private let link: IrLink
    private var connectTask: Task<Bool, Never>?

    init() {
        #if targetEnvironment(simulator)
        link = MockLink()
        #else
        let l = FlipperLink()
        l.clientName = "Apple Watch"
        link = l
        #endif
        load()
        link.onDisconnect = { [weak self] in
            Task { @MainActor in if self?.state == .connected { self?.state = .idle } }
        }
        link.onApprovalPending = { [weak self] b in
            Task { @MainActor in
                guard let self else { return }
                if b { self.state = .approval; WKInterfaceDevice.current().play(.notification) }
                else if self.state == .approval { self.state = .connecting }
            }
        }
        FavoriteSync.shared.onReceive = { [weak self] f in Task { @MainActor in self?.replace(f) } }
        FavoriteSync.shared.start()
    }

    // MARK: Baglanti

    func phase(_ p: ScenePhase) {
        switch p {
        case .active: if !favorites.isEmpty { Task { await connect() } }
        case .background:  // Flipper tek baglanti kabul eder: iPhone'a yer ac
            connectTask?.cancel()
            link.disconnect()
            state = .idle
        default: break
        }
    }

    @discardableResult
    func connect() async -> Bool {
        if state == .connected { return true }
        if let t = connectTask { return await t.value }  // ayni anda tek deneme
        let t = Task { () -> Bool in
            state = .connecting
            do {
                try await link.connect(timeout: 12)
                _ = try await link.hello()
                state = .connected
                return true
            } catch is CancellationError {
                return false
            } catch {
                link.disconnect()
                state = .failed(friendly(error))
                return false
            }
        }
        connectTask = t
        let ok = await t.value
        connectTask = nil
        return ok
    }

    func send(_ b: IrButton) async {
        guard await connect() else { WKInterfaceDevice.current().play(.failure); return }
        do {
            try await link.send(b.signal)
            WKInterfaceDevice.current().play(.click)
        } catch {
            state = .failed(friendly(error))
            WKInterfaceDevice.current().play(.failure)
        }
    }

    // MARK: Favoriler (saatte de saklanir: iPhone uzaktayken calissin)

    private var url: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("favorites.json")
    }

    private func load() {
        if let d = try? Data(contentsOf: url), let f = try? JSONDecoder().decode([FavoriteRemote].self, from: d) { favorites = f }
    }

    private func replace(_ f: [FavoriteRemote]) {
        let ilk = favorites.isEmpty && !f.isEmpty
        favorites = f
        if let d = try? JSONEncoder().encode(f) { try? d.write(to: url, options: .atomic) }
        if ilk, state == .idle { Task { await connect() } }
    }
}

// MARK: - Ekranlar

struct FavoritesList: View {
    @EnvironmentObject var model: WatchModel
    var body: some View {
        NavigationStack {
            List {
                StatusRow()
                if model.favorites.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(T("No remotes yet", "Kumanda yok"), systemImage: "star").font(.headline)
                        Text(T("Add a remote to favorites in Smart IR on your iPhone. It appears here automatically.",
                               "iPhone'daki Smart IR'da bir kumandayı favorilere ekle. Burada kendiliğinden görünür."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                ForEach(model.favorites) { f in
                    NavigationLink { WatchRemote(favorite: f) } label: {
                        Label {
                            Text(f.name).font(.headline).lineLimit(2)
                        } icon: {
                            Image(systemName: (DeviceCategory(rawValue: f.category) ?? .tv).symbol).foregroundStyle(Color.flipper)
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            .navigationTitle("Smart IR")
        }
    }
}

struct StatusRow: View {
    @EnvironmentObject var model: WatchModel
    var body: some View {
        Button { Task { await model.connect() } } label: {
            HStack(spacing: 8) {
                switch model.state {
                case .connecting, .approval: ProgressView().frame(width: 16, height: 16)
                case .connected: Circle().fill(.green).frame(width: 9, height: 9)
                default: Circle().fill(.orange).frame(width: 9, height: 9)
                }
                Text(text).font(.footnote).lineLimit(4).foregroundStyle(.primary)
            }
        }
        .disabled(model.state == .connected || model.state == .connecting || model.state == .approval)
    }
    private var text: String {
        switch model.state {
        case .idle: return T("Tap to connect", "Bağlanmak için dokun")
        case .connecting: return T("Connecting…", "Bağlanıyor…")
        case .approval: return T("Press Allow on the Flipper", "Flipper'da İzin ver'e bas")
        case .connected: return T("Flipper connected", "Flipper bağlı")
        case .failed(let e): return e
        }
    }
}

struct WatchRemote: View {
    @EnvironmentObject var model: WatchModel
    let favorite: FavoriteRemote
    @State private var crown = 0.0
    @State private var last = 0
    @State private var steps = 0
    @State private var draining = false

    private func key(_ n: String) -> IrButton? { favorite.remote.buttons.first { $0.name == n } }
    private var hasPad: Bool { key("Ok") != nil || key("Up") != nil }

    var body: some View {
        TabView {
            mainPage
            if hasPad { padPage }
            allPage
        }
        .tabViewStyle(.page)
        .navigationTitle(favorite.name)
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .bottom) {
            if case .failed(let e) = model.state {
                Text(e).font(.caption2).multilineTextAlignment(.center).padding(6)
                    .background(.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
            } else if model.state == .approval {
                Text(T("Press Allow on the Flipper", "Flipper'da İzin ver'e bas")).font(.caption2).padding(6)
                    .background(Color.flipper, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }

    private var mainPage: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                WKey(b: key("Power") ?? key("Power_off"), tint: .red)
                WKey(b: key("Mute"))
            }
            HStack(spacing: 6) {
                WKey(b: key("Vol_dn"))
                WKey(b: key("Vol_up"))
            }
            HStack(spacing: 6) {
                WKey(b: key("Ch_prev"))
                WKey(b: key("Ch_next"))
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 16)  // sayfa noktalari
        .ignoresSafeArea(edges: .bottom)
        .focusable(key("Vol_up") != nil)
        .digitalCrownRotation($crown, from: -10_000, through: 10_000, by: 1, sensitivity: .low,
                              isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, v in
            let n = Int(v.rounded())
            guard n != last else { return }
            steps = max(-3, min(3, steps + (n > last ? 1 : -1)))  // hizli cevirmede birikmesin
            last = n
            drain()
        }
    }

    /// Digital Crown adimlarini sirayla gonderir (her komut ~200 ms surer)
    private func drain() {
        guard !draining else { return }
        draining = true
        Task {
            while steps != 0 {
                let up = steps > 0
                steps += up ? -1 : 1
                if let b = key(up ? "Vol_up" : "Vol_dn") { await model.send(b) }
            }
            draining = false
        }
    }

    private var padPage: some View {
        Grid(horizontalSpacing: 5, verticalSpacing: 5) {
            GridRow { WKey(b: key("Back") ?? key("Exit")); WKey(b: key("Up")); WKey(b: key("Home") ?? key("Menu")) }
            GridRow { WKey(b: key("Left")); WKey(b: key("Ok"), tint: .flipper); WKey(b: key("Right")) }
            GridRow { WKey(b: key("Source")); WKey(b: key("Down")); WKey(b: key("Info") ?? key("Guide")) }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 16)  // sayfa noktalari
        .ignoresSafeArea(edges: .bottom)
    }

    private var allPage: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(favorite.remote.buttons) { b in WKey(b: b, full: true).frame(height: 44) }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 14)
        }
    }
}

/// Tek tus; kumandada yoksa yeri bos kalir (duzen kaymasin)
struct WKey: View {
    @EnvironmentObject var model: WatchModel
    let b: IrButton?
    var tint: Color? = nil
    var full = false

    var body: some View {
        if let b {
            let i = Keys.info(b.name)
            Button { Task { await model.send(b) } } label: {
                VStack(spacing: 1) {
                    if !i.symbol.isEmpty { Image(systemName: i.symbol).font(.body.weight(.semibold)) }
                    if i.symbol.isEmpty || full || ["Vol_up", "Vol_dn", "Ch_next", "Ch_prev"].contains(b.name) {
                        let t = full && i.label.isEmpty ? b.name : i.label
                        Text(t).font(.system(i.symbol.isEmpty ? .body : .caption2, design: .rounded).weight(.semibold))
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background((tint ?? Color(white: 0.2)).gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(i.label.isEmpty ? b.name : i.label)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
