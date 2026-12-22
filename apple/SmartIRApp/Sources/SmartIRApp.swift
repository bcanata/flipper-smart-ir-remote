import SmartIRKit
import SwiftUI

@main
struct SmartIRApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .bottom) {
                HomeView()
                ToastView().animation(.spring, value: model.toast)
            }
            .environmentObject(model)
            .tint(.flipper)
            .fullScreenCover(isPresented: Binding(get: { !model.onboarded }, set: { _ in })) {
                OnboardingView().environmentObject(model).tint(.flipper)
            }
            // Bluetooth izni ilk acilista degil, kullanici "Baglan" deyince istenir
            .task { if model.onboarded { await model.connect(quiet: true) } }
            .onChange(of: phase) { _, p in
                if p == .background { model.enterBackground() }
                if p == .active { Task { await model.becomeActive() } }
            }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var settings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    ConnectionHero()
                    if model.flipperAppOutdated { OutdatedNotice() }

                    if !model.favorites.isEmpty {
                        Text(T("My remotes", "Favorilerim")).font(.headline).padding(.leading, 4)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(model.favorites) { f in FavoriteCard(favorite: f) }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    Text(T("Device", "Cihaz")).font(.headline).padding(.leading, 4)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                              spacing: 12) {
                        ForEach(DeviceCategory.allCases) { c in CategoryTile(category: c) }
                    }
                    if let info = model.extended[model.category] {
                        ExtendedDatabaseCard(info: info)
                    }

                    Text(T("Find the remote", "Kumandayı bul")).font(.headline).padding(.leading, 4)
                    VStack(spacing: 12) {
                        NavigationLink {
                            BrandListView()
                        } label: {
                            ActionRow(symbol: "magnifyingglass", color: .blue,
                                      title: T("Pick the brand", "Markayı seç"),
                                      subtitle: T("\(model.database?.brands.count ?? 0) brands · fastest",
                                                  "\(model.database?.brands.count ?? 0) marka · en hızlısı"))
                        }
                        NavigationLink {
                            ScanView(title: T("Try all codes", "Tüm kodları dene"), source: .all)
                        } label: {
                            ActionRow(symbol: "dot.radiowaves.right", color: .flipper,
                                      title: T("Try all codes", "Tüm kodları dene"),
                                      subtitle: T("Brand unknown? Codes are sent one by one",
                                                  "Marka bilinmiyor mu? Kodlar sırayla gönderilir"))
                        }
                        NavigationLink {
                            IdentifyView()
                        } label: {
                            ActionRow(symbol: "wave.3.left", color: .purple,
                                      title: T("Read a working remote", "Çalışan kumandadan oku"),
                                      subtitle: T("Point it at the Flipper and press a key",
                                                  "Flipper'a doğrultup bir tuşa bas"))
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Smart IR Remote")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { BrandMark() }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { settings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel(T("Settings", "Ayarlar"))
                }
            }
            .sheet(isPresented: $settings) { SettingsView() }
        }
    }
}

/// Ust kisimdaki buyuk baglanti karti
struct ConnectionHero: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(.white.opacity(0.18)).frame(width: 58, height: 58)
                Image(systemName: model.isConnected ? "dot.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                    .font(.title2.weight(.semibold))
                    .symbolEffect(.variableColor.iterative, isActive: model.linkState == .connecting)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.title3.weight(.bold)).lineLimit(1)
                Text(subtitle).font(.footnote).opacity(0.9).lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: model.isConnected ? [.green, .teal] : [.flipper, Color(red: 0.9, green: 0.3, blue: 0.1)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if model.isConnected { return }
            Task { await model.connect() }
        }
        .contextMenu {
            if model.isConnected { Button(T("Disconnect", "Bağlantıyı kes"), role: .destructive) { model.disconnect() } }
        }
        .animation(.easeInOut, value: model.linkState)
    }

    var title: String {
        switch model.linkState {
        case .connected(let n): return n
        case .connecting where model.awaitingApproval: return T("Allow on the Flipper", "Flipper'da izin ver")
        case .connecting: return T("Connecting…", "Bağlanıyor…")
        default: return T("Tap to connect", "Bağlanmak için dokun")
        }
    }

    var subtitle: String {
        switch model.linkState {
        case .connected where model.demoMode && !screenshotMode:
            return T("Demo mode · nothing is transmitted", "Demo modu · sinyal gönderilmez")
        case .connected: return T("Ready · point the Flipper at the device", "Hazır · Flipper'ı cihaza doğrult")
        case .failed(let e): return e
        case .connecting where model.awaitingApproval:
            return T("Press the right button on the Flipper", "Flipper'da sağ tuşa bas")
        case .connecting: return T("Looking for your Flipper", "Flipper aranıyor")
        case .disconnected: return T("On the Flipper: Smart IR Remote → Phone link", "Flipper'da: Smart IR Remote → Telefon bağlantısı")
        }
    }
}

struct CategoryTile: View {
    @EnvironmentObject var model: AppModel
    let category: DeviceCategory

    var body: some View {
        let selected = model.category == category
        Button {
            withAnimation(.snappy) { model.category = category }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: category.symbol)
                    .font(.title2)
                    .foregroundStyle(selected ? .white : Color.flipper)
                Text(category.title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(selected ? .white : .primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(selected ? AnyShapeStyle(Color.flipper.gradient) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)))
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ActionRow: View {
    let symbol: String
    let color: Color
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}


/// Ana ekrandaki favori kumanda karti
struct FavoriteCard: View {
    @EnvironmentObject var model: AppModel
    let favorite: FavoriteRemote
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        let cat = DeviceCategory(rawValue: favorite.category) ?? .tv
        NavigationLink {
            RemoteView(remote: favorite.remote, suggestedName: favorite.name)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: cat.symbol).font(.title3).foregroundStyle(Color.flipper)
                    Spacer()
                    Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow)
                }
                Spacer(minLength: 0)
                Text(favorite.name).font(.subheadline.weight(.semibold)).lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(T("\(favorite.remote.buttons.count) keys", "\(favorite.remote.buttons.count) tuş"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(width: 150, height: 118, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { newName = favorite.name; renaming = true } label: {
                Label(T("Rename", "Yeniden adlandır"), systemImage: "pencil")
            }
            Button(role: .destructive) { model.removeFavorite(favorite) } label: {
                Label(T("Remove", "Kaldır"), systemImage: "star.slash")
            }
        }
        .alert(T("Rename", "Yeniden adlandır"), isPresented: $renaming) {
            TextField(T("Name", "Ad"), text: $newName)
            Button(T("Save", "Kaydet")) { model.renameFavorite(favorite, to: newName) }
            Button(T("Cancel", "Vazgeç"), role: .cancel) {}
        }
    }
}

/// Ust cubuktaki kucuk logo + yazi (buyuk baslik yerine)
struct BrandMark: View {
    var body: some View {
        HStack(spacing: 8) {
            AppLogo(size: 26)
            (Text("Smart IR").fontWeight(.bold) + Text(" Remote").fontWeight(.regular).foregroundColor(.secondary))
                .font(.system(.headline, design: .rounded))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Smart IR Remote")
    }
}

/// Uygulama ikonunun kucuk kopyasi, iOS ikon koselerine yakin yuvarlatmayla
struct AppLogo: View {
    let size: CGFloat
    var body: some View {
        Image("Logo").resizable().interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                .strokeBorder(.primary.opacity(0.08), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}
