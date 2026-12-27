import SmartIRKit
import SwiftUI
import WatchKit

@main
struct SmartIRWatchApp: App {
    @StateObject private var model = WatchModel()
    @Environment(\.scenePhase) private var phase

    @ViewBuilder private var root: some View {
        #if DEBUG
        ShotRoot()
        #else
        HomeList()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            root.environmentObject(model).tint(.flipper)
                .onChange(of: phase) { _, p in model.phase(p) }
        }
    }
}

/// Saat tek basina calisir: Flipper'a dogrudan baglanir, kod veritabani saattedir.
/// Favoriler iPhone ile iki yonlu eslenir.
@MainActor
final class WatchModel: ObservableObject {
    enum State: Equatable { case idle, connecting, approval, connected, failed(String) }
    @Published private(set) var state = State.idle
    @Published private(set) var favorites: [FavoriteRemote] = []

    @Published var category: DeviceCategory { didSet { UserDefaults.standard.set(category.rawValue, forKey: "kategori"); loadDatabase() } }
    @Published private(set) var database: IrDatabase?
    @Published private(set) var lastEvent: IrEvent?
    /// Flipper'da bizdekinden genis veritabani olan kategoriler
    @Published private(set) var extended: [DeviceCategory: DbFileInfo] = [:]
    @Published private(set) var progress: Double?
    @Published var note: String?

    @Published private(set) var demo = false

    private var link: IrLink
    private let store = FavoriteStore()
    private var connectTask: Task<Bool, Never>?

    init() {
        category = DeviceCategory(rawValue: UserDefaults.standard.string(forKey: "kategori") ?? "") ?? .tv
        let d = UserDefaults.standard.bool(forKey: "demo")
        demo = d
        link = Self.makeLink(demo: d)
        loadDatabase()
        attachLink()
        store.onChange = { [weak self] f in self?.favorites = f }
        store.start()
    }

    // MARK: Baglanti

    private static func makeLink(demo: Bool) -> IrLink {
        #if targetEnvironment(simulator)
        return MockLink()
        #else
        if demo { return MockLink() }
        let l = FlipperLink()
        l.clientName = "Apple Watch"
        return l
        #endif
    }

    private func attachLink() {
        link.onEvent = { [weak self] e in Task { @MainActor in self?.lastEvent = e } }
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
    }

    /// Demo: Flipper olmadan arayuzu denemek icin sahte baglanti; sinyal gonderilmez
    func setDemo(_ on: Bool) {
        guard on != demo, progress == nil else { return }
        connectTask?.cancel()
        connectTask = nil
        link.onEvent = nil; link.onDisconnect = nil; link.onApprovalPending = nil
        link.disconnect()
        link = Self.makeLink(demo: on)
        attachLink()
        demo = on
        UserDefaults.standard.set(on, forKey: "demo")
        extended = [:]
        lastEvent = nil
        state = .idle
        if on { Task { await connect() } }
    }

    func phase(_ p: ScenePhase) {
        switch p {
        case .active: if demo || UserDefaults.standard.bool(forKey: "baglandi") { Task { await connect() } }
        case .background:  // Flipper tek baglanti kabul eder: iPhone'a yer ac
            guard progress == nil else { return }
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
                let h = try await link.hello()
                state = .connected
                if !demo { UserDefaults.standard.set(true, forKey: "baglandi") }  // izin alindi: sonraki acilista kendiliginden baglan
                if h.protocolVersion >= 2, progress == nil { extended = DbFiles.pending((try? await link.dbInfo()) ?? []) }
                return true
            } catch is CancellationError {
                return false
            } catch {
                link.disconnect()
                guard !Task.isCancelled else { return false }
                var m = friendly(error)
                // Eski FAP (0.11 ve oncesi) saatle eslesemez; hic baglanmamissa sebebi soyle
                if !UserDefaults.standard.bool(forKey: "baglandi") {
                    m += "\n" + T("Apple Watch needs Smart IR Remote 0.12 or newer on the Flipper.",
                                  "Apple Watch için Flipper'da Smart IR Remote 0.12 veya üstü gerekir.")
                }
                state = .failed(m)
                return false
            }
        }
        connectTask = t
        let ok = await t.value
        connectTask = nil
        return ok
    }

    func send(_ b: IrButton) async { await send(b.signal) }

    @discardableResult
    func send(_ s: IrSignal) async -> Bool {
        guard progress == nil, await connect() else { WKInterfaceDevice.current().play(.failure); return false }
        do {
            try await link.send(s)
            WKInterfaceDevice.current().play(.click)
            return true
        } catch {
            state = .failed(friendly(error))
            WKInterfaceDevice.current().play(.failure)
            return false
        }
    }

    func listen(_ on: Bool) async {
        if on { lastEvent = nil; guard await connect() else { return } }
        guard state == .connected else { return }
        try? await link.listen(on)
    }

    // MARK: Veritabani

    private func loadDatabase() { database = DbFiles.open(category).db }

    func downloadExtended() async {
        guard let info = extended[category], progress == nil, await connect() else { return }
        let c = category
        progress = 0
        defer { progress = nil }
        do {
            let d = try await link.downloadDatabase(info) { p in
                Task { @MainActor [weak self] in if self?.progress != nil { self?.progress = p } }
            }
            try DbFiles.install(d, info, c)
            extended[c] = nil
            if c == category { loadDatabase() }
            WKInterfaceDevice.current().play(.success)
        } catch { note = friendly(error) }
    }

    /// Flipper'in SD kartina .ir olarak yazar ve Flipper favorilerine ekler
    func saveToFlipper(_ r: IrRemote, name: String) async {
        guard await connect() else { return }
        var ad = IrFile.safeName(name)
        if ad.isEmpty { ad = "Remote" }
        do {
            let g = try await link.writeFile(name: ad, contents: Data(IrFile.text(for: r).utf8), favorite: true)
            note = T("Saved on the Flipper: \(g).ir", "Flipper'a kaydedildi: \(g).ir")
            WKInterfaceDevice.current().play(.success)
        } catch { note = friendly(error) }
    }

    func favorite(for r: IrRemote) -> FavoriteRemote? { store.match(r) }
    func addFavorite(_ r: IrRemote, name: String) {
        if store.add(r, name: name, category: category) { WKInterfaceDevice.current().play(.success) }
    }
    func removeFavorite(_ f: FavoriteRemote) { store.remove(f) }
}

// MARK: - Ekranlar

struct HomeList: View {
    @EnvironmentObject var model: WatchModel
    var body: some View {
        NavigationStack {
            List {
                StatusRow()
                if !model.demo, model.state != .connected, !UserDefaults.standard.bool(forKey: "baglandi") {
                    Button(T("No Flipper? Try the demo", "Flipper yok mu? Demoyu dene")) { model.setDemo(true) }.font(.footnote)
                }
                if !model.favorites.isEmpty {
                    Section(T("My remotes", "Favorilerim")) {
                        ForEach(model.favorites) { f in
                            NavigationLink {
                                WatchRemote(remote: f.remote, name: f.name)
                            } label: {
                                Row(symbol: (DeviceCategory(rawValue: f.category) ?? .tv).symbol, title: f.name)
                            }
                            .swipeActions {
                                Button(role: .destructive) { model.removeFavorite(f) } label: { Image(systemName: "trash") }
                            }
                        }
                    }
                }
                Section(T("Find a remote", "Kumanda bul")) {
                    Picker(selection: $model.category) {
                        ForEach(DeviceCategory.allCases) { c in Label(c.title, systemImage: c.symbol).tag(c) }
                    } label: { Text(T("Device", "Cihaz")) }
                    .pickerStyle(.navigationLink)
                    if let i = model.extended[model.category] { ExtendedRow(info: i) }
                    NavigationLink { WatchBrands() } label: {
                        Row(symbol: "magnifyingglass", title: T("Pick the brand", "Markayı seç"))
                    }
                    NavigationLink { WatchScan(title: T("All codes", "Tüm kodlar"), brand: nil) } label: {
                        Row(symbol: "dot.radiowaves.right", title: T("Try all codes", "Tüm kodları dene"))
                    }
                    NavigationLink { WatchIdentify() } label: {
                        Row(symbol: "wave.3.left", title: T("Read a remote", "Kumandadan oku"))
                    }
                }
                if model.demo {
                    Section { Button(T("Exit demo", "Demodan çık")) { model.setDemo(false) } }
                }
            }
            .navigationTitle("Smart IR")
            .alert(model.note ?? "", isPresented: Binding(get: { model.note != nil }, set: { if !$0 { model.note = nil } })) {
                Button("OK") {}
            }
        }
    }
}

struct Row: View {
    let symbol: String
    let title: String
    var body: some View {
        Label { Text(title).lineLimit(2) } icon: { Image(systemName: symbol).foregroundStyle(Color.flipper) }
            .padding(.vertical, 4)
    }
}

/// Flipper'daki genis veritabanini saate kopyalama
struct ExtendedRow: View {
    @EnvironmentObject var model: WatchModel
    let info: DbFileInfo
    var body: some View {
        Button { Task { await model.downloadExtended() } } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(T("Get more \(model.category.title) codes", "Daha fazla \(model.category.title) kodu al")).font(.footnote.weight(.semibold))
                if let p = model.progress {
                    ProgressView(value: p)
                } else {
                    Text(T("From your Flipper, about \(max(10, Int(info.size) / 3600)) s", "Flipper'dan, yaklaşık \(max(10, Int(info.size) / 3600)) sn"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(model.progress != nil)
    }
}

// MARK: - Marka

struct WatchBrands: View {
    @EnvironmentObject var model: WatchModel
    @State private var query = ""

    private func letter(_ b: Brand) -> String {
        let c = b.name.prefix(1).uppercased()
        return c.first?.isLetter == true ? c : "#"
    }

    var body: some View {
        let all = model.database?.brands ?? []
        List {
            if query.isEmpty {
                Section(T("Popular", "Popüler")) {
                    ForEach(Array(all.sorted { $0.fileCount > $1.fileCount }.prefix(8))) { b in link(b) }
                }
                Section("A–Z") {  // once harf: 200'den fazla marka arasinda kaydirmamak icin
                    ForEach(Dictionary(grouping: all, by: letter).sorted { $0.key < $1.key }, id: \.key) { l, bs in
                        NavigationLink { List(bs) { b in link(b) }.navigationTitle(l) } label: {
                            HStack { Text(l).font(.headline); Spacer(); Text("\(bs.count)").font(.footnote).foregroundStyle(.secondary) }
                        }
                    }
                }
            } else {
                ForEach(all.filter { $0.name.localizedCaseInsensitiveContains(query) }) { b in link(b) }
            }
        }
        .searchable(text: $query, prompt: T("Search brand", "Marka ara"))
        .navigationTitle(model.category.title)
    }

    @ViewBuilder
    private func link(_ b: Brand) -> some View {
        NavigationLink {
            if let db = model.database, b.codeCount == 1, let c = db.codes(of: b).first {
                WatchRemote(remote: db.remote(for: c), name: b.name)
            } else {
                WatchScan(title: b.name, brand: b)
            }
        } label: { Text(b.name) }
    }
}

// MARK: - Tarama

struct WatchScan: View {
    @EnvironmentObject var model: WatchModel
    let title: String
    let brand: Brand?
    var autoplay = false

    @State private var key: TestKey = .volumeUp
    @State private var list: [CodeRef] = []
    @State private var index = -1
    @State private var loop: Task<Void, Never>?
    @State private var hit: CodeRef?
    @State private var warn = false
    @State private var warned = false
    @Environment(\.dismiss) private var dismiss
    private var oneByOne: Bool { model.category.oneByOne }
    private var current: CodeRef? { list.indices.contains(index) ? list[index] : nil }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                ForEach(TestKey.order(model.category)) { k in
                    Button { key = k } label: {
                        Image(systemName: k.symbol(model.category)).font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(k == key ? Color.flipper : Color(white: 0.2), in: Capsule())
                    }
                    .accessibilityLabel(k.title(model.category))
                }
            }
            .frame(height: 24)
            .disabled(loop != nil)
            VStack(spacing: 0) {
                Text("\(max(index + 1, 0)) / \(list.count)").font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
                Text(current.flatMap { model.database?.title(of: $0) } ?? "\(key.title(model.category)) · \(key.hint(model.category))")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 5) {
                control("backward.end.fill", T("Previous", "Önceki")) { step(-1) }
                if !oneByOne {
                control(loop == nil ? "play.fill" : "pause.fill", loop == nil ? T("Play", "Oynat") : T("Pause", "Duraklat"), tint: .flipper) {
                    loop == nil ? start() : pause()
                }
                }
                control("forward.end.fill", T("Next", "Sonraki"), tint: oneByOne ? .flipper : nil) { step(1) }
                    .disabled(oneByOne && index >= list.count - 1)
            }
            .frame(height: 34)
            Button { pause(); hit = current } label: {
                Label(T("It reacted", "Tepki verdi"), systemImage: "checkmark").font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(current == nil ? Color(white: 0.2) : .green, in: Capsule())
            }
            .frame(height: 30)
            .disabled(current == nil)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .padding(.bottom, 6)
        .ignoresSafeArea(edges: .bottom)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $hit) { c in
            if let db = model.database {
                let same = db.remotes(sharing: c, testKey: key, brand: brand)
                if same.count > 1 {
                    List(same, id: \.self) { s in
                        let name = remoteName(db.title(of: s))
                        NavigationLink(name) { WatchRemote(remote: db.remote(for: s), name: name) }
                    }
                    .navigationTitle(T("Same code", "Aynı kod"))
                } else {
                    WatchRemote(remote: db.remote(for: c), name: brand?.name ?? remoteName(db.title(of: c)))
                }
            }
        }
        .modifier(StateBanner())
        .onAppear {
            if list.isEmpty { key = TestKey.order(model.category)[0]; rebuild() }
            if autoplay && !oneByOne { start() }
            if oneByOne && !warned { warn = true }
        }
        .alert(HeaterWarning.title, isPresented: $warn) {
            Button(T("Continue", "Devam")) { warned = true }
            Button(T("Cancel", "Vazgeç"), role: .cancel) { dismiss() }
        } message: { Text(HeaterWarning.text) }
        .onChange(of: key) { _, _ in rebuild() }
        .onDisappear(perform: pause)
    }

    private func control(_ symbol: String, _ label: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(tint ?? Color(white: 0.2), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .accessibilityLabel(label)
        .disabled(list.isEmpty)
    }

    private func rebuild() {
        guard let db = model.database else { return }
        list = brand.map { db.scanList(brand: $0, testKey: key) } ?? db.scanList(testKey: key)
        index = -1
    }

    private func fire(_ i: Int) async -> Bool {
        guard list.indices.contains(i), let s = model.database?.testSignal(list[i], key) else { return false }
        index = i
        return await model.send(s)
    }

    private func step(_ d: Int) {
        pause()
        guard !list.isEmpty else { return }
        let i = min(max(index + d, 0), list.count - 1)
        Task { _ = await fire(i) }
    }

    private func start() {
        if index >= list.count - 1 { index = -1 }
        loop = Task {
            var i = index + 1
            while i < list.count, !Task.isCancelled, await fire(i) {
                try? await Task.sleep(nanoseconds: 800_000_000)
                i += 1
            }
            if !Task.isCancelled { loop = nil }
        }
    }

    private func pause() {
        loop?.cancel()
        loop = nil
    }
}

// MARK: - Calisan kumandadan okuma

struct WatchIdentify: View {
    @EnvironmentObject var model: WatchModel
    @State private var hit: CodeRef?

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "wave.3.left").font(.title2.weight(.semibold))
                    .frame(width: 52, height: 52).background(Color.purple.gradient, in: Circle())
                    .symbolEffect(.variableColor.iterative, isActive: model.lastEvent == nil && model.state == .connected)
                if let e = model.lastEvent {
                    result(e)
                } else {
                    Text(T("Point a working remote at the Flipper and press a button.",
                           "Çalışan bir kumandayı Flipper'a doğrultup bir tuşa bas."))
                        .font(.footnote).multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle(T("Read", "Oku"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $hit) { c in
            if let db = model.database { WatchRemote(remote: db.remote(for: c), name: db.title(of: c)) }
        }
        .modifier(StateBanner())
        .task { await model.listen(true) }
        .onDisappear { Task { await model.listen(false) } }
    }

    @ViewBuilder
    private func result(_ e: IrEvent) -> some View {
        if !e.decoded {
            Text(T("Unknown signal. Try another button.", "Tanınmayan sinyal. Başka bir tuş dene.")).font(.footnote)
        } else if let db = model.database, let c = db.family(protocolName: e.protocolName, address: e.address, command: e.command) {
            Text(db.title(of: c)).font(.headline).foregroundStyle(.green).multilineTextAlignment(.center)
            Button(T("Open remote", "Kumandayı aç")) { hit = c }.tint(.flipper)
        } else {
            Text(T("Not in the \(model.category.title) database. Try another device type.",
                   "\(model.category.title) veritabanında yok. Başka bir cihaz türü dene."))
                .font(.footnote).multilineTextAlignment(.center)
        }
    }
}

/// Hata ve onay bekleme durumu, her kumanda/tarama ekraninin altinda
struct StateBanner: ViewModifier {
    @EnvironmentObject var model: WatchModel
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if case .failed(let e) = model.state {
                Text(e).font(.caption2).multilineTextAlignment(.center).padding(6)
                    .background(.red.opacity(0.92), in: RoundedRectangle(cornerRadius: 8)).allowsHitTesting(false)
            } else if model.state == .approval {
                Text(T("Press Allow on the Flipper", "Flipper'da İzin ver'e bas")).font(.caption2.weight(.semibold)).padding(6)
                    .background(Color.flipper, in: RoundedRectangle(cornerRadius: 8)).allowsHitTesting(false)
            }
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
                Text(text).font(.footnote).lineLimit(8).foregroundStyle(.primary)
            }
        }
        .disabled(model.state == .connected || model.state == .connecting || model.state == .approval)
    }
    private var text: String {
        switch model.state {
        case .idle: return T("Tap to connect", "Bağlanmak için dokun")
        case .connecting: return T("Connecting…", "Bağlanıyor…")
        case .approval: return T("Press Allow on the Flipper", "Flipper'da İzin ver'e bas")
        case .connected: return model.demo ? T("Demo: nothing is sent", "Demo: sinyal gönderilmez") : T("Flipper connected", "Flipper bağlı")
        case .failed(let e): return e
        }
    }
}

struct WatchRemote: View {
    @EnvironmentObject var model: WatchModel
    let remote: IrRemote
    let name: String
    @State private var crown = 0.0
    @State private var last = 0
    @State private var steps = 0
    @State private var draining = false

    private func key(_ n: String) -> IrButton? { remote.buttons.first { $0.name == n } }
    private var hasPad: Bool { key("Ok") != nil || key("Up") != nil }

    var body: some View {
        TabView {
            mainPage
            if hasPad { padPage }
            allPage
        }
        .tabViewStyle(.page)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.favorite(for: remote) == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.addFavorite(remote, name: name) } label: { Image(systemName: "star.fill").foregroundStyle(.white) }
                        .accessibilityLabel(T("Add to favorites", "Favorilere ekle"))
                }
            }
        }
        .modifier(StateBanner())
    }

    /// Ses/kanal tusu olmayan kumanda (vantilator, isitici): Power ve ilk bes tus
    private var plain: [IrButton]? {
        guard !["Vol_up", "Vol_dn", "Ch_next", "Ch_prev"].contains(where: { key($0) != nil }) else { return nil }
        let p = key("Power") ?? key("Power_off")
        return Array(((p.map { [$0] } ?? []) + remote.buttons.filter { $0.name != p?.name }).prefix(6))
    }

    @ViewBuilder private var mainPage: some View {
        if let bs = plain {
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(0..<3) { r in
                    GridRow {
                        ForEach(0..<2) { c in
                            let b = bs.indices.contains(r * 2 + c) ? bs[r * 2 + c] : nil
                            WKey(b: b, tint: b?.name.hasPrefix("Power") == true ? .red : nil, full: true)
                        }
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 16)
            .ignoresSafeArea(edges: .bottom)
        } else { volumePage }
    }

    private var volumePage: some View {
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
                ForEach(remote.buttons) { b in WKey(b: b, full: true).frame(height: 44) }
            }
            .padding(.horizontal, 4)
            Button { Task { await model.saveToFlipper(remote, name: name) } } label: {
                Label(T("Save to Flipper", "Flipper'a kaydet"), systemImage: "square.and.arrow.down").font(.footnote.weight(.semibold))
            }
            .tint(.flipper)
            .padding(.top, 6)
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

#if DEBUG
/// App Store goruntuleri: "-screenshots -ekran scan|remote|identify" ile ekran dogrudan acilir
struct ShotRoot: View {
    @EnvironmentObject var model: WatchModel
    var body: some View {
        switch UserDefaults.standard.string(forKey: "ekran") {
        case "scan":
            NavigationStack {
                if model.category.oneByOne {
                    WatchScan(title: model.category.title, brand: nil)
                } else if let b = model.database?.brands.first(where: { $0.name == "Samsung" }) { WatchScan(title: b.name, brand: b, autoplay: true) }
            }
        case "remote":
            NavigationStack {
                if let f = model.favorites.first(where: { $0.category == "tv" }) { WatchRemote(remote: f.remote, name: "TV") }
            }
        case "identify": NavigationStack { WatchIdentify() }
        default: HomeList()
        }
    }
}
#endif
