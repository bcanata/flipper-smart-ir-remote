import SmartIRKit
import SwiftUI

// MARK: - Markalar

struct BrandListView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""

    var body: some View {
        let brands = (model.database?.brands ?? []).filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
        }
        let groups = Dictionary(grouping: brands) { String($0.name.prefix(1)).uppercased() }
        List {
            ForEach(groups.keys.sorted(), id: \.self) { letter in
                Section(letter) {
                    ForEach(groups[letter]!) { b in
                        NavigationLink {
                            BrandDestination(brand: b)
                        } label: {
                            HStack {
                                Text(b.name)
                                Spacer()
                                Text("\(b.codeCount)").foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: T("Search brand", "Marka ara"))
        .navigationTitle(T("Brands", "Markalar"))
    }
}

/// Tek kodu olan marka kumandayi dogrudan acar, digerleri markanin kodlarini tarar
struct BrandDestination: View {
    @EnvironmentObject var model: AppModel
    let brand: Brand
    var body: some View {
        if let db = model.database, db.codes(of: brand).count == 1, let c = db.codes(of: brand).first {
            RemoteView(remote: db.remote(for: c), suggestedName: brand.name)
        } else {
            ScanView(title: brand.name, source: .brand(brand))
        }
    }
}

// MARK: - Tarama

struct ScanView: View {
    enum Source: Equatable { case all, brand(Brand) }
    @EnvironmentObject var model: AppModel
    let title: String
    let source: Source

    @State private var testKey: TestKey = .volumeUp
    @State private var list: [CodeRef] = []
    @State private var index = -1
    @State private var running = false
    @State private var interval = 0.8
    @State private var hit: CodeRef?
    @State private var loop: Task<Void, Never>?

    var body: some View {
        let db = model.database
        VStack(spacing: 18) {
            Picker(T("Test key", "Deneme tuşu"), selection: $testKey) {
                ForEach([TestKey.volumeUp, .mute, .power]) { k in
                    Label(k.title, systemImage: k.symbol).tag(k)
                }
            }
            .pickerStyle(.segmented)
            .disabled(running)
            Text(testKey.hint).font(.caption).foregroundStyle(.secondary)

            VStack(spacing: 6) {
                Text(index >= 0 && index < list.count ? db?.title(of: list[index]) ?? "" : "–")
                    .font(.title3.bold()).multilineTextAlignment(.center)
                Text(index >= 0 && index < list.count ? db?.describe(list[index]) ?? "" : " ")
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                ProgressView(value: Double(max(index + 1, 0)), total: Double(max(list.count, 1)))
                Text("\(max(index + 1, 0)) / \(list.count)").font(.caption).monospacedDigit()
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))

            HStack(spacing: 14) {
                Button { step(-1) } label: { Image(systemName: "backward.fill") }
                Button { step(0) } label: { Image(systemName: "arrow.clockwise") }
                Button {
                    running ? pause() : start()
                } label: {
                    Image(systemName: running ? "pause.fill" : "play.fill").frame(width: 44)
                }
                .buttonStyle(.borderedProminent)
                Button { step(1) } label: { Image(systemName: "forward.fill") }
            }
            .font(.title2)
            .buttonStyle(.bordered)
            .disabled(list.isEmpty)

            VStack(alignment: .leading) {
                Text(T("Interval", "Aralık") + String(format: ": %.1f s", interval)).font(.caption)
                Slider(value: $interval, in: 0.3...2.0, step: 0.1)
            }

            Button {
                pause()
                if index >= 0 && index < list.count { hit = list[index] }
            } label: {
                Label(T("This one works!", "Bu çalıştı!"), systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(.green).controlSize(.large)
            .disabled(index < 0)
            Spacer()
        }
        .padding()
        .navigationTitle(title)
        .navigationDestination(item: $hit) { code in
            if let db = model.database { RemoteView(remote: db.remote(for: code), suggestedName: title) }
        }
        .onAppear(perform: rebuild)
        .onChange(of: testKey) { _, _ in rebuild() }
        .onDisappear(perform: pause)
    }

    private func rebuild() {
        guard let db = model.database else { return }
        switch source {
        case .all: list = db.scanList(testKey: testKey)
        case .brand(let b): list = db.scanList(brand: b, testKey: testKey)
        }
        index = -1
    }

    private func fire(_ i: Int) async {
        guard let db = model.database, i >= 0, i < list.count, let s = db.testSignal(list[i], testKey) else { return }
        index = i
        if !(await model.send(s)) { pause() }
    }

    private func step(_ d: Int) {
        pause()
        let i = d == 0 ? max(index, 0) : min(max(index + d, 0), list.count - 1)
        Task { await fire(i) }
    }

    private func start() {
        guard model.isConnected else { model.toast = T("Connect to your Flipper first", "Önce Flipper'a bağlan"); return }
        running = true
        loop = Task {
            var i = index + 1
            while running && i < list.count && !Task.isCancelled {
                await fire(i)
                try? await Task.sleep(nanoseconds: UInt64(interval * 1e9))
                i += 1
            }
            running = false
        }
    }

    private func pause() {
        running = false
        loop?.cancel()
    }
}

// MARK: - Kumanda

struct RemoteView: View {
    @EnvironmentObject var model: AppModel
    let remote: IrRemote
    let suggestedName: String
    @State private var saving = false
    @State private var name = ""

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 10)], spacing: 10) {
                ForEach(remote.buttons) { b in
                    Button {
                        Task {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            await model.send(b.signal)
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: symbol(for: b.name)).font(.title3)
                            Text(b.name).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, minHeight: 58)
                    }
                    .buttonStyle(.bordered)
                    .tint(b.name == "Power" ? .red : .accentColor)
                }
            }
            .padding()
        }
        .navigationTitle(remote.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button {
                name = IrFile.safeName(suggestedName.replacingOccurrences(of: " ", with: "_"))
                saving = true
            } label: { Label(T("Save to Flipper", "Flipper'a kaydet"), systemImage: "square.and.arrow.down") }
                .disabled(!model.isConnected || remote.buttons.isEmpty)
        }
        .alert(T("Save to Flipper", "Flipper'a kaydet"), isPresented: $saving) {
            TextField(T("Name", "Ad"), text: $name).autocorrectionDisabled()
            Button(T("Save", "Kaydet")) { Task { await model.save(remote, as: name) } }
            Button(T("Cancel", "Vazgeç"), role: .cancel) {}
        } message: {
            Text("/ext/infrared/<name>.ir")
        }
    }

    func symbol(for name: String) -> String {
        switch name {
        case "Power": return "power"
        case "Mute": return "speaker.slash"
        case "Vol_up": return "speaker.plus"
        case "Vol_dn": return "speaker.minus"
        case "Ch_next": return "chevron.up.square"
        case "Ch_prev": return "chevron.down.square"
        case "Up": return "arrow.up"
        case "Down": return "arrow.down"
        case "Left": return "arrow.left"
        case "Right": return "arrow.right"
        case "Ok": return "circle.circle"
        case "Menu": return "line.3.horizontal"
        case "Back", "Exit": return "arrow.uturn.backward"
        case "Home": return "house"
        case "Source": return "rectangle.on.rectangle"
        case "Info": return "info.circle"
        case "Play": return "play"
        case "Pause": return "pause"
        case "Stop": return "stop"
        default: return name.count == 1 && name.first!.isNumber ? "\(name).circle" : "circle.dotted"
        }
    }
}

// MARK: - Tani

struct IdentifyView: View {
    @EnvironmentObject var model: AppModel
    @State private var match: CodeRef?

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "wave.3.left").font(.system(size: 56)).foregroundStyle(.tint)
                .symbolEffect(.variableColor.iterative, isActive: model.isConnected)
            Text(T("Point a working remote at the Flipper and press any button.",
                   "Çalışan bir kumandayı Flipper'a doğrultup bir tuşa bas."))
                .multilineTextAlignment(.center)
            if let e = model.lastEvent {
                if e.decoded {
                    Text("\(e.protocolName) · addr \(String(e.address, radix: 16, uppercase: true)) · cmd \(String(e.command, radix: 16, uppercase: true))")
                        .font(.callout.monospaced())
                    if let db = model.database, let c = db.family(protocolName: e.protocolName, address: e.address) {
                        Text(db.title(of: c)).font(.title3.bold())
                        Button(T("Open remote", "Kumandayı aç")) { match = c }.buttonStyle(.borderedProminent)
                    } else {
                        Text(T("Not in the \(model.category.title) database", "\(model.category.title) veritabanında yok"))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(T("Unknown (raw) signal, \(e.rawCount) timings", "Tanınmayan (ham) sinyal, \(e.rawCount) süre"))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding()
        .navigationTitle(T("Identify", "Tanı"))
        .navigationDestination(item: $match) { c in
            if let db = model.database { RemoteView(remote: db.remote(for: c), suggestedName: db.title(of: c)) }
        }
        .task { await model.listen(true) }
        .onDisappear { Task { await model.listen(false) } }
    }
}
