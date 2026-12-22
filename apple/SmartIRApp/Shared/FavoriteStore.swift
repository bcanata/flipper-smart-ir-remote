// Favoriler: dosyada saklanir, iPhone ile Apple Watch arasinda iki yonlu eslenir.
import Foundation
import SmartIRKit

/// Eslenen durum. Silinenlerin kimligi de tasinir; yoksa karsi taraf onlari geri getirirdi.
struct FavoriteState: Codable, Equatable {
    var favorites: [FavoriteRemote] = []
    var deleted: [String: Date] = [:]

    func merged(with o: FavoriteState) -> FavoriteState {
        var out = FavoriteState()
        out.deleted = deleted.merging(o.deleted) { max($0, $1) }
        var byId: [UUID: FavoriteRemote] = [:]
        for f in favorites + o.favorites where out.deleted[f.id.uuidString] == nil {
            if let e = byId[f.id], e.stamp >= f.stamp { continue }
            byId[f.id] = f
        }
        out.favorites = byId.values.sorted { ($0.created, $0.id.uuidString) > ($1.created, $1.id.uuidString) }
        return out
    }

    static func == (a: FavoriteState, b: FavoriteState) -> Bool {
        a.deleted.keys == b.deleted.keys && a.favorites.map(\.id) == b.favorites.map(\.id)
            && a.favorites.map(\.name) == b.favorites.map(\.name)
    }
}

@MainActor
final class FavoriteStore {
    private(set) var state = FavoriteState()
    var onChange: (([FavoriteRemote]) -> Void)?

    private let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    /// Dosyalari okur ve karsi cihazla eslemeyi baslatir
    func start() {
        if let d = try? Data(contentsOf: dir.appendingPathComponent("favorites.json")),
           let f = try? JSONDecoder().decode([FavoriteRemote].self, from: d) { state.favorites = f }
        if let d = try? Data(contentsOf: dir.appendingPathComponent("deleted.json")),
           let s = try? JSONDecoder().decode([String: Date].self, from: d) { state.deleted = s }
        onChange?(state.favorites)
        FavoriteSync.shared.onReceive = { [weak self] s in Task { @MainActor in self?.receive(s) } }
        FavoriteSync.shared.start()
        FavoriteSync.shared.send(state)
    }

    func match(_ r: IrRemote) -> FavoriteRemote? {
        state.favorites.first { $0.remote.title == r.title && $0.remote.buttons.count == r.buttons.count }
    }

    @discardableResult
    func add(_ r: IrRemote, name: String, category: DeviceCategory) -> Bool {
        guard match(r) == nil else { return false }
        let ad = name.trimmingCharacters(in: .whitespaces)
        state.favorites.insert(FavoriteRemote(name: ad.isEmpty ? r.title : ad, category: category.rawValue, remote: r), at: 0)
        commit(send: true)
        return true
    }

    func remove(_ f: FavoriteRemote) {
        state.favorites.removeAll { $0.id == f.id }
        state.deleted[f.id.uuidString] = Date()
        commit(send: true)
    }

    func rename(_ f: FavoriteRemote, to name: String) {
        guard let i = state.favorites.firstIndex(where: { $0.id == f.id }), !name.isEmpty else { return }
        state.favorites[i].name = name
        state.favorites[i].modified = Date()
        commit(send: true)
    }

    private func receive(_ o: FavoriteState) {
        let m = state.merged(with: o)
        let farkli = m != o  // bizde onlarda olmayan bir sey var: geri gonder
        if m != state { state = m; commit(send: false) }
        if farkli { FavoriteSync.shared.send(state) }
    }

    private func commit(send: Bool) {
        if let d = try? JSONEncoder().encode(state.favorites) {
            try? d.write(to: dir.appendingPathComponent("favorites.json"), options: .atomic)
        }
        if let d = try? JSONEncoder().encode(state.deleted) {
            try? d.write(to: dir.appendingPathComponent("deleted.json"), options: .atomic)
        }
        onChange?(state.favorites)
        if send { FavoriteSync.shared.send(state) }
    }
}
