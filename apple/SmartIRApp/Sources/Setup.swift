import SmartIRKit
import SwiftUI

/// Ilk acilis: uygulamanin ne yaptigini ve Flipper tarafinda ne gerektigini anlatir.
/// Bluetooth izni ancak kullanici "Baglan"a basinca istenir.
struct OnboardingView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 10) {
                        AppLogo(size: 84)
                            .shadow(color: Color.flipper.opacity(0.35), radius: 14, y: 6)
                            .padding(.bottom, 6)
                        Text("Smart IR Remote").font(.system(.largeTitle, design: .rounded).weight(.bold))
                        Text(T("Your iPhone finds the right remote; your Flipper Zero sends the infrared signal.",
                               "Doğru kumandayı iPhone bulur; kızılötesi sinyali Flipper Zero gönderir."))
                            .font(.title3).foregroundStyle(.secondary)
                    }
                    .padding(.top, 40)

                    Step(n: 1, title: T("Install the Flipper app", "Flipper uygulamasını kur"),
                         text: T("Copy Smart IR Remote (free, open source) to your Flipper's apps/Infrared folder.",
                                 "Smart IR Remote'u (ücretsiz, açık kaynak) Flipper'ın apps/Infrared klasörüne kopyala."),
                         link: (T("Download from GitHub", "GitHub'dan indir"), AppModel.releasesURL))
                    Step(n: 2, title: T("Open Phone link", "Telefon bağlantısını aç"),
                         text: T("On the Flipper: Apps → Infrared → Smart IR Remote → Phone link.",
                                 "Flipper'da: Uygulamalar → Infrared → Smart IR Remote → Telefon bağlantısı."),
                         link: nil)
                    Step(n: 3, title: T("Connect", "Bağlan"),
                         text: T("The first time, allow this iPhone on the Flipper's screen. Bluetooth is used only to talk to your Flipper.",
                                 "İlk seferde Flipper ekranında bu iPhone'a izin ver. Bluetooth yalnız Flipper'la konuşmak için kullanılır."),
                         link: nil)
                }
                .padding(.horizontal, 24)
            }
            VStack(spacing: 12) {
                Button {
                    model.onboarded = true
                    Task { await model.connect() }
                } label: {
                    Text(T("Connect to Flipper", "Flipper'a bağlan")).font(.headline)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    model.setDemo(true)
                    model.onboarded = true
                    Task { await model.connect() }
                } label: {
                    Text(T("No Flipper? Try the demo", "Flipper yok mu? Demoyu dene")).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .padding(24)
        }
    }

    struct Step: View {
        let n: Int
        let title: String
        let text: String
        let link: (String, URL)?
        var body: some View {
            HStack(alignment: .top, spacing: 14) {
                Text("\(n)").font(.headline).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(Color.flipper, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(text).font(.subheadline).foregroundStyle(.secondary)
                    if let link { Link(link.0, destination: link.1).font(.subheadline.weight(.semibold)) }
                }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(T("Demo mode", "Demo modu"), isOn: Binding(get: { model.demoMode },
                                                                    set: { model.setDemo($0) }))
                } footer: {
                    Text(T("Use the app without a Flipper. Nothing is transmitted.",
                           "Uygulamayı Flipper olmadan kullan. Hiçbir sinyal gönderilmez."))
                }
                Section(T("Code database", "Kod veritabanı")) {
                    ForEach(DeviceCategory.allCases) { c in
                        HStack {
                            Label(c.title, systemImage: c.symbol)
                            Spacer()
                            Text(model.usingExtended.contains(c) ? T("Extended", "Genişletilmiş") : T("Built-in", "Dahili"))
                                .foregroundStyle(.secondary)
                        }
                        .swipeActions {
                            if model.usingExtended.contains(c) {
                                Button(T("Remove", "Kaldır"), role: .destructive) { model.removeExtended(c) }
                            }
                        }
                    }
                }
                Section {
                    Link(T("Flipper app (GitHub)", "Flipper uygulaması (GitHub)"), destination: AppModel.releasesURL)
                    Link(T("Privacy policy", "Gizlilik politikası"), destination: AppModel.privacyURL)
                    Link(T("Support", "Destek"), destination: AppModel.supportURL)
                } footer: {
                    Text(T("Smart IR Remote is not affiliated with Flipper Devices Inc. Version ",
                           "Smart IR Remote, Flipper Devices Inc. ile bağlantılı değildir. Sürüm ")
                         + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                }
            }
            .navigationTitle(T("Settings", "Ayarlar"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(T("Done", "Bitti")) { dismiss() } }
        }
    }
}

/// Flipper'da paketteki surumden daha genis bir veritabani varsa indirmeyi onerir
struct ExtendedDatabaseCard: View {
    @EnvironmentObject var model: AppModel
    let info: DbFileInfo

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.title3.weight(.semibold)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Color.indigo.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(T("More \(model.category.title) codes on your Flipper", "Flipper'da daha fazla \(model.category.title) kodu var"))
                    .font(.body.weight(.semibold))
                if let p = model.downloadProgress {
                    ProgressView(value: p)
                    Text(T("Keep the Flipper close…", "Flipper'ı yakında tut…")).font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text(T("Copy them to this phone (\(info.size / 1024) KB, about \(max(10, Int(info.size) / 3600)) s)",
                           "Bu telefona kopyala (\(info.size / 1024) KB, yaklaşık \(max(10, Int(info.size) / 3600)) sn)"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if model.downloadProgress == nil {
                Button(T("Get", "Al")) { Task { await model.downloadExtended() } }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Flipper'daki uygulama bu iPhone surumunden eski
struct OutdatedNotice: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(T("Update the Flipper app", "Flipper uygulamasını güncelle")).font(.subheadline.weight(.semibold))
                Text(T("Remotes work, but some features need the latest Smart IR Remote on the Flipper.",
                       "Kumandalar çalışır; bazı özellikler için Flipper'da en yeni Smart IR Remote gerekir."))
                    .font(.footnote).foregroundStyle(.secondary)
                Link(T("Download", "İndir"), destination: AppModel.releasesURL).font(.footnote.weight(.semibold))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
