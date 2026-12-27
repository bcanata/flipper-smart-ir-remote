// .uir veritabani (Flipper uygulamasiyla ayni dosyalar) icin Swift sarmalayici.
// Okuma Flipper'daki C kodu (uir_db.c) ile yapilir.
import CUIR
import Foundation

public enum DeviceCategory: String, CaseIterable, Identifiable, Sendable {
    case tv, audio = "ses", projector = "projeksiyon", setTopBox = "uydu", heater = "isitici"
    public var id: String { rawValue }
    public var fileName: String { rawValue + ".uir" }
    /// Isitici/vantilator: tarama kendiliginden ilerlemez, ayni kod bir kez denenir (Flipper uygulamasiyla ayni)
    public var oneByOne: Bool { self == .heater }
}

/// Deneme tusu: UirFam.test_cmd / UirHamSet.test indeksleri. Isiticida mute = Swing, volumeUp = Timer.
public enum TestKey: Int, CaseIterable, Identifiable, Sendable {
    case power = 0, mute = 1, volumeUp = 2
    public var id: Int { rawValue }
}

public enum IrSignal: Sendable, Equatable, Codable {
    case parsed(protocolName: String, address: UInt32, command: UInt32)
    case raw(frequency: UInt32, duty: Float, timings: [UInt32])
}

public struct IrButton: Identifiable, Sendable, Codable {
    public var id = UUID()
    public let name: String
    public let signal: IrSignal
    public init(name: String, signal: IrSignal) {
        self.name = name
        self.signal = signal
    }
}

public struct IrRemote: Sendable, Codable {
    public let title: String
    public let buttons: [IrButton]
    public init(title: String, buttons: [IrButton]) {
        self.title = title
        self.buttons = buttons
    }
}

/// Tarama listesindeki bir kod: aile ya da (cozulemeyen) ham set
public enum CodeRef: Hashable, Sendable {
    case family(Int)
    case rawSet(Int)

    init(_ v: UInt16) { self = v & 0x8000 != 0 ? .rawSet(Int(v & 0x7FFF)) : .family(Int(v)) }
}

public struct Brand: Identifiable, Sendable, Hashable {
    public let id: Int
    public let name: String
    public let codeCount: Int
    public let fileCount: Int
}

private final class DataBox {
    let data: Data
    init(_ d: Data) { data = d }
}

private let okuCallback: UirOku = { ctx, offset, buf, len in
    guard let ctx, let buf else { return false }
    let box = Unmanaged<DataBox>.fromOpaque(ctx).takeUnretainedValue()
    let start = Int(offset)
    guard start >= 0, start + len <= box.data.count else { return false }
    box.data.withUnsafeBytes { src in _ = memcpy(buf, src.baseAddress! + start, len) }
    return true
}

public final class IrDatabase: @unchecked Sendable {
    public let category: DeviceCategory
    private var db = UirDb()
    private let box: DataBox
    public let brands: [Brand]

    public init(data: Data, category: DeviceCategory) throws {
        self.category = category
        box = DataBox(data)
        let ctx = Unmanaged.passUnretained(box).toOpaque()
        guard uir_db_ac(&db, okuCallback, ctx) else {
            throw NSError(domain: "SmartIR", code: 1, userInfo: [NSLocalizedDescriptionKey: "invalid database"])
        }
        var list: [Brand] = []
        var m = UirMarka()
        for i in 0..<Int(db.h.n_marka) where uir_db_marka(&db, UInt16(i), &m) {
            list.append(Brand(id: i, name: Self.cString(&m.ad), codeCount: Int(m.sayi), fileCount: Int(m.dosya)))
        }
        brands = list
    }

    public convenience init(url: URL, category: DeviceCategory) throws {
        try self.init(data: try Data(contentsOf: url), category: category)
    }

    deinit { uir_db_kapat(&db) }

    public var familyCount: Int { Int(db.h.n_fam) }
    public var rawSetCount: Int { Int(db.h.n_hamset) }

    // MARK: - Tarama listeleri

    /// Bu deneme tusu olan butun aileler (veritabani sirasi: yaygin olanlar once), sonra ham setler
    public func scanList(testKey: TestKey) -> [CodeRef] {
        let bit = UInt8(1 << testKey.rawValue)
        var out: [CodeRef] = []
        for i in 0..<familyCount where db.fam[i].test_mask & bit != 0 && protocolSupported(Int(db.fam[i].proto)) {
            out.append(.family(i))
        }
        let raw = (0..<rawSetCount).filter { db.hamset[$0].tara & UInt16(bit) != 0 }.map { CodeRef.rawSet($0) }
        // isiticida en yaygin kodlar ham setlerde: onlar once
        return category.oneByOne ? raw + unique(out, testKey) : out + raw
    }

    // MARK: - Ayni kodu kullanan kumandalar (yalniz isitici)

    private func head(_ i: Int, _ key: TestKey) -> (t: [UInt16], n: UInt16)? {
        let idx = withUnsafeBytes(of: db.hamset[i].test) { $0.load(fromByteOffset: key.rawValue * 2, as: UInt16.self) }
        var t = [UInt16](repeating: 0, count: Int(UIR_BENZER_MAX)), n: UInt16 = 0
        return idx != 0xFFFF && uir_db_ham_bas(&db, idx, &t, &n) ? (t, n) : nil
    }

    private func sameCode(_ a: CodeRef, _ b: CodeRef, _ key: TestKey) -> Bool {
        if a == b { return true }
        switch (a, b) {
        case (.family, .family):
            guard let s = testSignal(a, key) else { return false }
            return s == testSignal(b, key)
        case let (.rawSet(i), .rawSet(j)):
            guard let x = head(i, key), let y = head(j, key) else { return false }
            return uir_sure_benzer(x.t, x.n, y.t, y.n)
        default: return false
        }
    }

    private func unique(_ list: [CodeRef], _ key: TestKey) -> [CodeRef] {
        var out: [CodeRef] = []
        for c in list where !out.contains(where: { sameCode($0, c, key) }) { out.append(c) }
        return out
    }

    /// Tepki veren kodu kullanan butun kumandalar (kendisi dahil); isitici disinda yalniz kendisi
    public func remotes(sharing code: CodeRef, testKey: TestKey, brand: Brand? = nil) -> [CodeRef] {
        guard category.oneByOne else { return [code] }
        let all = brand.map { codes(of: $0) }
            ?? (0..<familyCount).map { CodeRef.family($0) } + (0..<rawSetCount).map { CodeRef.rawSet($0) }
        return all.filter { sameCode(code, $0, testKey) }
    }

    public func codes(of brand: Brand) -> [CodeRef] {
        var m = UirMarka()
        guard uir_db_marka(&db, UInt16(brand.id), &m) else { return [] }
        var buf = [UInt16](repeating: 0, count: Int(m.sayi))
        let n = uir_db_marka_kodlari(&db, &m, &buf, m.sayi)
        return buf.prefix(Int(n)).map(CodeRef.init)
    }

    public func scanList(brand: Brand, testKey: TestKey) -> [CodeRef] {
        let list = codes(of: brand).filter { testSignal($0, testKey) != nil }
        return category.oneByOne ? unique(list, testKey) : list
    }

    // MARK: - Sinyaller

    public func testSignal(_ code: CodeRef, _ key: TestKey) -> IrSignal? {
        switch code {
        case .family(let i):
            let f = db.fam[i]
            guard f.test_mask & UInt8(1 << key.rawValue) != 0 else { return nil }
            let cmd = withUnsafeBytes(of: f.test_cmd) { $0.load(fromByteOffset: key.rawValue * 4, as: UInt32.self) }
            return .parsed(protocolName: protocolName(Int(f.proto)), address: f.address, command: cmd)
        case .rawSet(let i):
            let t = withUnsafeBytes(of: db.hamset[i].test) { $0.load(fromByteOffset: key.rawValue * 2, as: UInt16.self) }
            return t == 0xFFFF ? nil : rawSignal(Int(t))
        }
    }

    /// Kodun ait oldugu setin (ya da ham setin) adi
    public func title(of code: CodeRef) -> String {
        switch code {
        case .family(let i):
            var s = UirSet()
            return uir_db_set(&db, db.fam[i].set, &s) ? Self.cString(&s.ad) : "?"
        case .rawSet(let i):
            var hs = db.hamset[i]
            return Self.cString(&hs.ad)
        }
    }

    public func describe(_ code: CodeRef) -> String {
        switch code {
        case .family(let i):
            let f = db.fam[i]
            return "\(protocolName(Int(f.proto))) · addr \(String(f.address, radix: 16, uppercase: true))"
        case .rawSet: return "RAW"
        }
    }

    // MARK: - Kumanda

    /// Flipper uygulamasiyla ayni: setin butun ailelerinden adli tuslar (ayni ad bir kez)
    public func remote(for code: CodeRef) -> IrRemote {
        var buttons: [IrButton] = []
        var seen = Set<String>()
        switch code {
        case .family(let fi):
            var s = UirSet()
            guard uir_db_set(&db, db.fam[fi].set, &s) else { return IrRemote(title: "?", buttons: []) }
            for i in Int(s.fam_first)..<Int(s.fam_first) + Int(s.fam_count) {
                var f = db.fam[i]
                guard protocolSupported(Int(f.proto)) else { continue }
                var cmds = [UirCmd](repeating: UirCmd(), count: Int(f.cmd_count))
                let n = uir_db_komutlar(&db, &f, &cmds, f.cmd_count)
                for c in cmds.prefix(Int(n)) {
                    guard let p = uir_db_ad(&db, c.ad) else { continue }
                    let name = String(cString: p)
                    guard seen.insert(name).inserted else { continue }
                    buttons.append(IrButton(name: name, signal: .parsed(
                        protocolName: protocolName(Int(f.proto)), address: f.address, command: c.command)))
                }
            }
            return IrRemote(title: Self.cString(&s.ad), buttons: buttons)
        case .rawSet(let hi):
            var hs = db.hamset[hi]
            for j in 0..<Int(hs.ham_count) {
                var h = UirHam()
                guard uir_db_ham(&db, UInt16(Int(hs.ham_first) + j), &h), let p = uir_db_ad(&db, h.ad) else { continue }
                let name = String(cString: p)
                guard seen.insert(name).inserted, let sig = rawSignal(Int(hs.ham_first) + j) else { continue }
                buttons.append(IrButton(name: name, signal: sig))
            }
            return IrRemote(title: Self.cString(&hs.ad), buttons: buttons)
        }
    }

    /// Tanı: cozulen (protokol, adres) ile aileyi bul; adresi paylasanlarda komutu taniyan secilir
    public func family(protocolName: String, address: UInt32, command: UInt32) -> CodeRef? {
        let i = uir_db_aile_komutla_bul(&db, protocolName, address, command)
        return i >= 0 ? .family(Int(i)) : nil
    }

    // MARK: - Yardimcilar

    private func rawSignal(_ idx: Int) -> IrSignal? {
        var h = UirHam()
        guard uir_db_ham(&db, UInt16(idx), &h) else { return nil }
        var t = [UInt32](repeating: 0, count: Int(h.n))
        guard uir_db_ham_sureler(&db, &h, &t) else { return nil }
        return .raw(frequency: h.frekans, duty: h.duty, timings: t)
    }

    private func protocolName(_ i: Int) -> String {
        guard i < Int(db.h.n_proto) else { return "?" }
        return String(cString: UnsafeRawPointer(db.proto + i).assumingMemoryBound(to: CChar.self))
    }

    private static let flipperProtocols: Set<String> = [
        "NEC", "NECext", "NEC42", "NEC42ext", "Samsung32", "RC5", "RC5X", "RC6", "SIRC", "SIRC15", "SIRC20",
        "Kaseikyo", "RCA", "Pioneer",
    ]

    private func protocolSupported(_ i: Int) -> Bool { Self.flipperProtocols.contains(protocolName(i)) }

    static func cString<T>(_ tuple: inout T) -> String {
        withUnsafeBytes(of: &tuple) { raw in
            let b = raw.bindMemory(to: UInt8.self)
            let n = b.firstIndex(of: 0) ?? b.count
            return String(decoding: b.prefix(n), as: UTF8.self)
        }
    }
}

// MARK: - .ir dosyasi (Flipper bicimi)

public enum IrFile {
    public static func text(for remote: IrRemote) -> String {
        var s = "Filetype: IR signals file\nVersion: 1\n"
        for b in remote.buttons {
            s += "# \nname: \(b.name)\n"
            switch b.signal {
            case let .parsed(p, a, c):
                s += "type: parsed\nprotocol: \(p)\naddress: \(hex4(a))\ncommand: \(hex4(c))\n"
            case let .raw(f, d, t):
                s += "type: raw\nfrequency: \(f)\nduty_cycle: \(String(format: "%.6f", d))\n"
                s += "data: " + t.map(String.init).joined(separator: " ") + "\n"
            }
        }
        return s
    }

    static func hex4(_ v: UInt32) -> String {
        (0..<4).map { String(format: "%02X", (v >> (8 * $0)) & 0xFF) }.joined(separator: " ")
    }

    /// Flipper'in kabul ettigi dosya adi
    public static func safeName(_ s: String) -> String {
        let ok = s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "_" || $0 == "-" }
        return String(String.UnicodeScalarView(ok).prefix(32))
    }
}

extension FlipperLink {
    /// Sinyali Flipper'a gonder (parsed ya da ham)
    public func send(_ signal: IrSignal) async throws {
        switch signal {
        case let .parsed(p, a, c):
            try await send(protocolName: p, address: a, command: c)
        case let .raw(f, d, t):
            try await sendRaw(frequency: f, dutyPercent: UInt8(max(1, min(100, Int(d * 100)))),
                              timings: t.prefix(1024).map { UInt16(min($0, 65535)) })
        }
    }
}
