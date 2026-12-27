// Kod veritabanlari: paketteki (CC0) + Flipper'dan indirilen genisletilmis surum.
import Foundation
import SmartIRKit

@MainActor
enum DbFiles {
    /// Flipper uygulamasindaki kategori sirasi (kat_dosya)
    static let flipperOrder: [DeviceCategory] = [.tv, .audio, .projector, .setTopBox, .heater]
    /// Bu surumun okuyabildigi .uir bicimi
    static let supportedFormat: UInt16 = 4

    static func bundled(_ c: DeviceCategory) -> URL? {
        Bundle.main.url(forResource: c.rawValue, withExtension: "uir")
            ?? Bundle.main.url(forResource: c.rawValue, withExtension: "uir", subdirectory: "Databases")
    }

    static func cached(_ c: DeviceCategory) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("db", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(c.fileName)
    }

    private static var crcs: [URL: UInt32] = [:]
    private static func crc(_ url: URL) -> UInt32? {
        if let c = crcs[url] { return c }
        guard let d = try? Data(contentsOf: url) else { return nil }
        let c = crc32(d)
        crcs[url] = c
        return c
    }

    static func isExtended(_ c: DeviceCategory) -> Bool { FileManager.default.fileExists(atPath: cached(c).path) }

    static func open(_ c: DeviceCategory) -> (db: IrDatabase?, extended: Bool) {
        if isExtended(c), let db = try? IrDatabase(url: cached(c), category: c) { return (db, true) }
        return (bundled(c).flatMap { try? IrDatabase(url: $0, category: c) }, false)
    }

    /// Flipper'da bizdekinden farkli olan (indirilebilecek) kategoriler
    static func pending(_ infos: [DbFileInfo]) -> [DeviceCategory: DbFileInfo] {
        var out: [DeviceCategory: DbFileInfo] = [:]
        for i in infos where Int(i.category) < flipperOrder.count && i.size > 0 && i.format == supportedFormat {
            let c = flipperOrder[Int(i.category)]
            if isExtended(c), crc(cached(c)) == i.crc32 { continue }
            if let b = bundled(c), crc(b) == i.crc32 { continue }
            out[c] = i
        }
        return out
    }

    static func install(_ data: Data, _ info: DbFileInfo, _ c: DeviceCategory) throws {
        _ = try IrDatabase(data: data, category: c)  // acilamiyorsa kaydetme
        try data.write(to: cached(c), options: .atomic)
        crcs[cached(c)] = info.crc32
    }

    static func remove(_ c: DeviceCategory) {
        try? FileManager.default.removeItem(at: cached(c))
        crcs[cached(c)] = nil
    }
}
