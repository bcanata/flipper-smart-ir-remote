import SmartIRKit
import SwiftUI

// MARK: - Markalar

struct BrandListView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""

    /// En cok dosyada gecen markalar (bilinen markalar) ustte
    private var popular: [Brand] {
        Array((model.database?.brands ?? []).sorted { $0.fileCount > $1.fileCount }.prefix(8))
    }

    var body: some View {
        let brands = (model.database?.brands ?? []).filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
        }
        let groups = Dictionary(grouping: brands) { b -> String in
            let c = b.name.prefix(1).uppercased()
            return c.first?.isLetter == true ? c : "#"
        }
        ScrollViewReader { proxy in
            List {
                if query.isEmpty {
                    Section(T("Popular", "Popüler")) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(popular) { b in
                                    NavigationLink { BrandDestination(brand: b) } label: {
                                        Text(b.name).font(.subheadline.weight(.semibold))
                                            .padding(.horizontal, 14).padding(.vertical, 9)
                                            .background(Color.flipper.opacity(0.12), in: Capsule())
                                            .foregroundStyle(Color.flipper)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    }
                }
                ForEach(groups.keys.sorted(), id: \.self) { letter in
                    Section(letter) {
                        ForEach(groups[letter]!) { b in
                            NavigationLink { BrandDestination(brand: b) } label: { BrandRow(brand: b) }
                        }
                    }
                    .id(letter)
                }
            }
            .overlay(alignment: .trailing) {
                if query.isEmpty { LetterIndex(letters: groups.keys.sorted()) { proxy.scrollTo($0, anchor: .top) } }
            }
        }
        .searchable(text: $query, prompt: T("Search brand", "Marka ara"))
        .navigationTitle(T("Brands", "Markalar"))
        .toolbar { ToolbarItem(placement: .topBarTrailing) { ConnectionPill() } }
    }
}

struct BrandRow: View {
    let brand: Brand
    var body: some View {
        HStack(spacing: 12) {
            Text(String(brand.name.prefix(1)).uppercased())
                .font(.headline.weight(.bold))
                .foregroundStyle(Color.flipper)
                .frame(width: 34, height: 34)
                .background(Color.flipper.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(brand.name)
            Spacer()
            Text(brand.codeCount == 1 ? T("1 code", "1 kod") : T("\(brand.codeCount) codes", "\(brand.codeCount) kod"))
                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }
    }
}

/// Sag kenarda harf dizini: dokununca/surukleyince o harfe gider
struct LetterIndex: View {
    let letters: [String]
    let jump: (String) -> Void
    @State private var current: String?

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height / CGFloat(max(letters.count, 1))
            VStack(spacing: 0) {
                ForEach(letters, id: \.self) { l in
                    Text(l).font(.system(size: 10, weight: .bold)).foregroundStyle(Color.flipper)
                        .frame(width: 22, height: h)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let i = min(max(Int(v.location.y / h), 0), letters.count - 1)
                if current != letters[i] { current = letters[i]; jump(letters[i]) }
            }.onEnded { _ in current = nil })
            .sensoryFeedback(.selection, trigger: current)
        }
        .frame(width: 22)
        .padding(.vertical, 90)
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
    @State private var flash = 0
    @State private var warn = false
    @State private var warned = false
    @Environment(\.dismiss) private var dismiss
    private var oneByOne: Bool { model.category.oneByOne }

    var body: some View {
        let db = model.database
        let current: CodeRef? = index >= 0 && index < list.count ? list[index] : nil
        ScrollView {
            VStack(spacing: 18) {
                ConnectBanner()

                // Deneme tusu
                HStack(spacing: 10) {
                    ForEach(TestKey.order(model.category)) { k in
                        let sel = k == testKey
                        Button { testKey = k } label: {
                            VStack(spacing: 6) {
                                Image(systemName: k.symbol(model.category)).font(.title3)
                                Text(k.title(model.category)).font(.footnote.weight(.semibold))
                                Text(k.hint(model.category)).font(.caption2).opacity(0.75)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .foregroundStyle(sel ? .white : .primary)
                            .background {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(sel ? AnyShapeStyle(Color.flipper.gradient) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)))
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(running)
                    }
                }

                // Gonderilen kod
                VStack(spacing: 14) {
                    ZStack {
                        Circle().stroke(Color.flipper.opacity(0.15), lineWidth: 10)
                        Circle()
                            .trim(from: 0, to: list.isEmpty ? 0 : CGFloat(index + 1) / CGFloat(list.count))
                            .stroke(Color.flipper.gradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeOut(duration: 0.25), value: index)
                        VStack(spacing: 2) {
                            Text("\(max(index + 1, 0))").font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                            Text("/ \(list.count)").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 150, height: 150)
                    .scaleEffect(flash % 2 == 1 ? 1.04 : 1)
                    .animation(.spring(response: 0.2, dampingFraction: 0.5), value: flash)

                    Text(current.flatMap { db?.title(of: $0) } ?? (oneByOne ? T("Tap Next to send the first code", "İlk kod için Sonraki'ne dokun")
                        : T("Press play to start", "Başlamak için oynat'a bas")))
                        .font(.title3.weight(.bold)).multilineTextAlignment(.center)
                    Text(current.flatMap { db?.describe($0) } ?? " ")
                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                // Kontroller
                HStack(spacing: 10) {
                    control(T("Previous", "Önceki"), "backward.end.fill") { step(-1) }
                    control(T("Resend", "Tekrar"), "arrow.counterclockwise") { step(0) }
                    Button { oneByOne ? step(1) : running ? pause() : start() } label: {
                        Image(systemName: oneByOne ? "forward.end.fill" : running ? "pause.fill" : "play.fill")
                            .font(.title.weight(.bold))
                            .frame(width: 72, height: 72)
                    }
                    .buttonStyle(KeyStyle(shape: .circle, tint: .flipper))
                    .frame(width: 72, height: 72)
                    .accessibilityLabel(oneByOne ? T("Next", "Sonraki") : running ? T("Pause", "Duraklat") : T("Play", "Oynat"))
                    .disabled(oneByOne && index >= list.count - 1)
                    if !oneByOne {
                    control(T("Next", "Sonraki"), "forward.end.fill") { step(1) }
                    Menu {
                        Picker(T("Interval", "Aralık"), selection: $interval) {
                            ForEach([0.4, 0.6, 0.8, 1.2, 1.6, 2.0], id: \.self) { v in
                                Text(String(format: "%.1f s", v)).tag(v)
                            }
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "timer").font(.title3)
                            Text(String(format: "%.1f s", interval)).font(.caption2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    }
                }
                .disabled(list.isEmpty)

                Text(T("Point the Flipper at the device. When it reacts, tap the green button.",
                       "Flipper'ı cihaza doğrult. Cihaz tepki verince yeşil düğmeye bas."))
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .safeAreaInset(edge: .bottom) {
            Button {
                pause()
                hit = current
            } label: {
                Label(T("It reacted, this is it!", "Tepki verdi, bu kod!"), systemImage: "checkmark.circle.fill")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent).tint(.green).controlSize(.large)
            .disabled(current == nil)
            .padding(.horizontal).padding(.bottom, 6)
            .background(.bar)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { ConnectionPill() } }
        .navigationDestination(item: $hit) { code in
            if let db = model.database {
                let same = db.remotes(sharing: code, testKey: testKey, brand: brand)
                if same.count > 1 {
                    SameCodeView(codes: same)
                } else {
                    RemoteView(remote: db.remote(for: code), suggestedName: oneByOne && brand == nil ? db.title(of: code) : title)
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: flash)
        .onAppear {
            if list.isEmpty { testKey = TestKey.order(model.category)[0] }
            if list.isEmpty || !oneByOne { rebuild() }
            if oneByOne && !warned { warn = true }
        }
        .alert(HeaterWarning.title, isPresented: $warn) {
            Button(T("Continue", "Devam")) { warned = true }
            Button(T("Cancel", "Vazgeç"), role: .cancel) { dismiss() }
        } message: { Text(HeaterWarning.text) }
        .onChange(of: testKey) { _, _ in rebuild() }
        .onDisappear(perform: pause)
    }

    private var brand: Brand? { if case .brand(let b) = source { return b }; return nil }

    private func control(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.title3)
                Text(label).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .buttonStyle(KeyStyle(shape: .rounded))
        .frame(height: 60)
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
        flash += 1
        if !(await model.send(s)) { pause() }
    }

    private func step(_ d: Int) {
        pause()
        let i = d == 0 ? max(index, 0) : min(max(index + d, 0), list.count - 1)
        Task { await fire(i) }
    }

    private func start() {
        guard model.isConnected else { model.toast = T("Connect to your Flipper first", "Önce Flipper'a bağlan"); return }
        if index >= list.count - 1 { index = -1 }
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

/// Tepki veren kodu birden cok kumanda kullaniyor: kullanici kendininkini secer
struct SameCodeView: View {
    @EnvironmentObject var model: AppModel
    let codes: [CodeRef]

    var body: some View {
        List {
            Section {
                if let db = model.database {
                    ForEach(codes, id: \.self) { c in
                        let name = remoteName(db.title(of: c))
                        NavigationLink(name) { RemoteView(remote: db.remote(for: c), suggestedName: name) }
                    }
                }
            } footer: {
                Text(T("These remotes use the same code. Pick the one that looks like yours; if some buttons do nothing, try another.",
                       "Bu kumandalar aynı kodu kullanıyor. Seninkine benzeyeni seç; bazı tuşlar çalışmazsa başka birini dene."))
            }
        }
        .navigationTitle(T("\(codes.count) remotes", "\(codes.count) kumanda"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Tani

struct IdentifyView: View {
    @EnvironmentObject var model: AppModel
    @State private var match: CodeRef?
    @State private var pulse = false

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                ConnectBanner()

                ZStack {
                    ForEach(0..<3) { i in
                        Circle().stroke(Color.purple.opacity(0.35), lineWidth: 2)
                            .scaleEffect(pulse ? 1.6 : 0.6)
                            .opacity(pulse ? 0 : 1)
                            .animation(.easeOut(duration: 2).repeatForever(autoreverses: false).delay(Double(i) * 0.6),
                                       value: pulse)
                    }
                    Image(systemName: "wave.3.left")
                        .font(.system(size: 44, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 104, height: 104)
                        .background(Color.purple.gradient, in: Circle())
                }
                .frame(height: 220)
                .onAppear { pulse = model.isConnected }
                .onChange(of: model.isConnected) { _, v in pulse = v }

                Text(T("Point a working remote at the Flipper and press any button.",
                       "Çalışan bir kumandayı Flipper'a doğrultup herhangi bir tuşa bas."))
                    .font(.headline).multilineTextAlignment(.center)

                if let e = model.lastEvent {
                    result(e)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding()
            .animation(.spring, value: model.lastEvent?.command)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(T("Identify", "Tanı"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { ConnectionPill() } }
        .navigationDestination(item: $match) { c in
            if let db = model.database { RemoteView(remote: db.remote(for: c), suggestedName: db.title(of: c)) }
        }
        .sensoryFeedback(.success, trigger: model.lastEvent?.command)
        .task(id: model.isConnected) { await model.listen(true) }
        .onDisappear { Task { await model.listen(false) } }
    }

    @ViewBuilder
    private func result(_ e: IrEvent) -> some View {
        VStack(spacing: 12) {
            if e.decoded {
                Text("\(e.protocolName) · addr \(String(e.address, radix: 16, uppercase: true)) · cmd \(String(e.command, radix: 16, uppercase: true))")
                    .font(.callout.monospaced()).foregroundStyle(.secondary)
                if let db = model.database, let c = db.family(protocolName: e.protocolName, address: e.address, command: e.command) {
                    Label(db.title(of: c), systemImage: "checkmark.seal.fill")
                        .font(.title3.weight(.bold)).foregroundStyle(.green)
                    Button { match = c } label: {
                        Label(T("Open remote", "Kumandayı aç"), systemImage: "appletvremote.gen4.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                } else {
                    Label(T("Not in the \(model.category.title) database", "\(model.category.title) veritabanında yok"),
                          systemImage: "questionmark.circle")
                        .foregroundStyle(.secondary)
                    Text(T("Try another device type on the home screen.", "Ana ekranda başka bir cihaz türü dene."))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Label(T("Unknown (raw) signal, \(e.rawCount) timings", "Tanınmayan (ham) sinyal, \(e.rawCount) süre"),
                      systemImage: "waveform.path")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
