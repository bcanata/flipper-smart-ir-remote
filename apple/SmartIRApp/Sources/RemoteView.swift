import SmartIRKit
import SwiftUI

/// Gercek kumanda duzeni: yalniz kumandada bulunan tus gruplari gosterilir,
/// gruplara girmeyenler "Diger" bolumunde toplanir.
struct RemoteView: View {
    @EnvironmentObject var model: AppModel
    let remote: IrRemote
    let suggestedName: String
    @State private var saving = false
    @State private var naming = false
    @State private var name = ""
    @State private var lastPressed: String?

    private var keys: [String: IrButton] {
        Dictionary(remote.buttons.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
    }

    static let ustSira = ["Power", "Source", "Mute"]
    static let yon = ["Up", "Down", "Left", "Right", "Ok"]
    static let rocker = ["Vol_up", "Vol_dn", "Ch_next", "Ch_prev"]
    static let gezinti = ["Back", "Home", "Menu", "Exit", "Info", "Guide"]
    static let rakam = (0...9).map(String.init)
    static let oynat = ["Rewind", "Play", "Pause", "Stop", "Forward"]
    static let renk = ["Red", "Green", "Yellow", "Blue"]
    static let uygulama = ["Netflix", "Youtube"]

    var body: some View {
        let k = keys
        let kullanilan = Set(Self.ustSira + Self.yon + Self.rocker + Self.gezinti + Self.rakam + Self.oynat + Self.renk + Self.uygulama)
        let diger = remote.buttons.filter { !kullanilan.contains($0.name) }

        ScrollView {
            VStack(spacing: 22) {
                ConnectBanner()

                // Ust sira: Power - Kaynak - Sessiz
                HStack(spacing: 14) {
                    slot(k["Power"], shape: .circle, tint: .red).frame(width: 64, height: 64)
                    Spacer()
                    slot(k["Source"], shape: .capsule).frame(width: 96, height: 48)
                    Spacer()
                    slot(k["Mute"], shape: .circle).frame(width: 64, height: 64)
                }
                .padding(.horizontal, 6)

                // Ses - yon halkasi - kanal
                if hasAny(k, Self.yon + Self.rocker) {
                    HStack(alignment: .center, spacing: 14) {
                        rockerView(k["Vol_up"], k["Vol_dn"], label: T("VOL", "SES"))
                        dpad(k)
                        rockerView(k["Ch_next"], k["Ch_prev"], label: "CH")
                    }
                }

                if hasAny(k, Self.gezinti) {
                    row(Self.gezinti.compactMap { k[$0] }, height: 52)
                }

                if hasAny(k, Self.rakam) {
                    let sira = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", ""]
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                        ForEach(Array(sira.enumerated()), id: \.offset) { _, n in
                            if let b = k[n] {
                                key(b, shape: .rounded).frame(height: 52)
                            } else {
                                Color.clear.frame(height: 52)
                            }
                        }
                    }
                }

                if hasAny(k, Self.oynat) { row(Self.oynat.compactMap { k[$0] }, height: 48, shape: .capsule) }

                if hasAny(k, Self.renk) {
                    HStack(spacing: 10) {
                        ForEach(Self.renk, id: \.self) { r in
                            if let b = k[r] {
                                key(b, shape: .capsule, tint: renkTint(r), showLabel: false).frame(height: 30)
                            }
                        }
                    }
                }

                if hasAny(k, Self.uygulama) { row(Self.uygulama.compactMap { k[$0] }, height: 48) }

                if !diger.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(T("More", "Diğer")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                            ForEach(diger) { b in key(b, shape: .rounded).frame(height: 50) }
                        }
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(remoteName(remote.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { ConnectionPill() }
            ToolbarItem(placement: .topBarTrailing) {
                let fav = model.favorite(for: remote)
                Button {
                    if let fav { model.removeFavorite(fav) } else { name = suggestedName; naming = true }
                } label: {
                    Image(systemName: fav == nil ? "star" : "star.fill")
                        .foregroundStyle(fav == nil ? Color.primary : Color.yellow)
                }
                .accessibilityLabel(fav == nil ? T("Add to favorites", "Favorilere ekle") : T("Remove from favorites", "Favorilerden çıkar"))
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                name = IrFile.safeName(suggestedName.replacingOccurrences(of: " ", with: "_"))
                saving = true
            } label: {
                Label(T("Save to Flipper", "Flipper'a kaydet"), systemImage: "square.and.arrow.down.fill")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!model.isConnected || remote.buttons.isEmpty)
            .padding(.horizontal).padding(.bottom, 6)
            .background(.bar)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: lastPressed)
        .sheet(isPresented: $saving) {
            SaveSheet(remote: remote, name: name).presentationDetents([.medium])
        }
        .alert(T("Add to favorites", "Favorilere ekle"), isPresented: $naming) {
            TextField(T("Name", "Ad"), text: $name)
            Button(T("Add", "Ekle")) { model.addFavorite(remote, name: name) }
            Button(T("Cancel", "Vazgeç"), role: .cancel) {}
        } message: {
            Text(T("Quick access from the home screen.", "Ana ekrandan hızlı erişim."))
        }
    }

    // MARK: - Parcalar

    private func hasAny(_ k: [String: IrButton], _ names: [String]) -> Bool { names.contains { k[$0] != nil } }

    @ViewBuilder
    private func slot(_ b: IrButton?, shape: KeyStyle.Shape, tint: Color? = nil) -> some View {
        if let b { key(b, shape: shape, tint: tint) } else { Color.clear }
    }

    private func key(_ b: IrButton, shape: KeyStyle.Shape, tint: Color? = nil, showLabel: Bool = true) -> some View {
        let info = Keys.info(b.name)
        return Button {
            lastPressed = b.name + UUID().uuidString
            Task { await model.send(b.signal) }
        } label: {
            VStack(spacing: 2) {
                if !info.symbol.isEmpty { Image(systemName: info.symbol).font(.title3) }
                if showLabel && !info.label.isEmpty {
                    Text(info.label).font(info.symbol.isEmpty ? .body.weight(.bold) : .caption2)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            .padding(4)
        }
        .buttonStyle(KeyStyle(shape: shape, tint: tint))
        .accessibilityLabel(info.label.isEmpty ? b.name : info.label)
    }

    private func row(_ bs: [IrButton], height: CGFloat, shape: KeyStyle.Shape = .rounded) -> some View {
        HStack(spacing: 10) {
            ForEach(bs) { b in key(b, shape: shape).frame(height: height) }
        }
    }

    /// Dikey ses/kanal tusu: ust +, alt -
    private func rockerView(_ up: IrButton?, _ dn: IrButton?, label: String) -> some View {
        VStack(spacing: 0) {
            if let up { key(up, shape: .rounded, showLabel: false).frame(height: 64) } else { Color.clear.frame(height: 64) }
            Text(label).font(.caption2.weight(.bold)).foregroundStyle(.secondary).padding(.vertical, 4)
            if let dn { key(dn, shape: .rounded, showLabel: false).frame(height: 64) } else { Color.clear.frame(height: 64) }
        }
        .frame(width: 64)
        .opacity(up == nil && dn == nil ? 0 : 1)
    }

    /// Yon halkasi ve OK
    private func dpad(_ k: [String: IrButton]) -> some View {
        let d: CGFloat = 176
        return ZStack {
            Circle().fill(Color(.secondarySystemBackground)).frame(width: d, height: d)
                .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
            VStack {
                arrow(k["Up"]); Spacer(); arrow(k["Down"])
            }.frame(height: d - 12)
            HStack {
                arrow(k["Left"]); Spacer(); arrow(k["Right"])
            }.frame(width: d - 12)
            if let ok = k["Ok"] {
                key(ok, shape: .circle, tint: .flipper).frame(width: 70, height: 70)
            }
        }
        .frame(width: d, height: d)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func arrow(_ b: IrButton?) -> some View {
        if let b {
            Button {
                lastPressed = b.name + UUID().uuidString
                Task { await model.send(b.signal) }
            } label: {
                Image(systemName: Keys.info(b.name).symbol).font(.title2.weight(.bold)).frame(width: 46, height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(b.name)
        } else {
            Color.clear.frame(width: 46, height: 46)
        }
    }

    private func renkTint(_ r: String) -> Color {
        switch r { case "Red": return .red; case "Green": return .green; case "Yellow": return .yellow; default: return .blue }
    }
}


/// Flipper'a kaydetme sayfasi: ad + Flipper favorilerine ekle
struct SaveSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let remote: IrRemote
    @State var name: String
    @State private var flipperFavorite = true
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(T("Name", "Ad"), text: $name)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                } footer: {
                    Text("/ext/infrared/\(IrFile.safeName(name)).ir")
                }
                Section {
                    Toggle(isOn: $flipperFavorite) {
                        Label(T("Add to Flipper favorites", "Flipper favorilerine ekle"), systemImage: "star.fill")
                    }
                } footer: {
                    Text(T("Shows up in the Flipper's Archive → Favorites and in Smart IR Remote → Favorites.",
                           "Flipper'da Arşiv → Favoriler'de ve Smart IR Remote → Favoriler'de görünür."))
                }
            }
            .navigationTitle(T("Save to Flipper", "Flipper'a kaydet"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(T("Cancel", "Vazgeç")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button(T("Save", "Kaydet")) {
                            busy = true
                            Task {
                                await model.save(remote, as: name, flipperFavorite: flipperFavorite)
                                busy = false
                                dismiss()
                            }
                        }
                        .disabled(IrFile.safeName(name).isEmpty)
                    }
                }
            }
        }
    }
}
