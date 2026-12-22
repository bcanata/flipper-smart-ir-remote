// Favori durumunu iPhone ile Apple Watch arasinda tasir (WatchConnectivity, iki yonlu).
import Foundation
import WatchConnectivity

final class FavoriteSync: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = FavoriteSync()
    var onReceive: (@Sendable (FavoriteState) -> Void)?
    private let lock = NSLock()
    private var pending: Data?

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    static func encode(_ f: FavoriteState) -> Data? {
        guard let j = try? JSONEncoder().encode(f) else { return nil }
        return try? (j as NSData).compressed(using: .zlib) as Data
    }

    static func decode(_ d: Data) -> FavoriteState? {
        guard let j = try? (d as NSData).decompressed(using: .zlib) as Data else { return nil }
        return try? JSONDecoder().decode(FavoriteState.self, from: j)
    }

    func send(_ state: FavoriteState) {
        guard let d = Self.encode(state) else { return }
        lock.withLock { pending = d }
        flush()
    }

    private func flush() {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated, let d = lock.withLock({ pending }) else { return }
        #if os(iOS)
        guard s.isPaired, s.isWatchAppInstalled else { return }  // kurulunca sessionWatchStateDidChange yeniden dener
        #endif
        do {
            // ayni icerik ikinci kez gonderilmez; zaman damgasi yeni kurulan saate de ulasmasini saglar
            if d.count < 60_000 {
                try s.updateApplicationContext(["fav": d, "t": Date().timeIntervalSince1970])
            } else {
                let u = FileManager.default.temporaryDirectory.appendingPathComponent("fav-\(UUID().uuidString).z")
                try d.write(to: u)
                s.transferFile(u, metadata: nil)
            }
            lock.withLock { pending = nil }
        } catch { print("favori esitleme: \(error)") }
    }

    private func receive(_ d: Data?) {
        guard let d, let f = Self.decode(d) else { return }
        onReceive?(f)
    }

    func session(_ s: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        receive(s.receivedApplicationContext["fav"] as? Data)
        flush()
    }
    func session(_ s: WCSession, didReceiveApplicationContext c: [String: Any]) { receive(c["fav"] as? Data) }
    func session(_ s: WCSession, didReceive file: WCSessionFile) { receive(try? Data(contentsOf: file.fileURL)) }
    #if os(iOS)
    func sessionDidBecomeInactive(_ s: WCSession) {}
    func sessionDidDeactivate(_ s: WCSession) { s.activate() }
    func sessionWatchStateDidChange(_ s: WCSession) { flush() }
    #endif
}
