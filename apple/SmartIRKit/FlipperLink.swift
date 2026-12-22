// Flipper "Telefon baglantisi" modu icin BLE istemcisi (docs/PROTOCOL.md).
// Cerceveleme Flipper ile ayni C kodunu (uir_proto.c) kullanir.
@preconcurrency import CoreBluetooth
import CUIR
import Foundation

public enum LinkError: Error, CustomStringConvertible {
    case bluetoothUnavailable(String)
    case notFound
    case notConnected
    case timeout(String)
    case status(request: UInt8, code: UInt8)
    case badResponse(String)
    case notApproved  // Flipper'da reddedildi ya da zamaninda onaylanmadi

    public var description: String {
        switch self {
        case .bluetoothUnavailable(let s): return "Bluetooth unavailable (\(s))"
        case .notFound: return "Flipper not found (is Phone link open?)"
        case .notConnected: return "not connected"
        case .timeout(let s): return "timeout: \(s)"
        case .status(let r, let c): return String(format: "request 0x%02X failed with status %d", r, c)
        case .badResponse(let s): return "bad response: \(s)"
        case .notApproved: return "not approved on the Flipper"
        }
    }
}

public struct HelloInfo: Sendable {
    public let protocolVersion: UInt8
    public let maxPayload: Int
    public let appVersion: String
    public let deviceName: String
    public init(protocolVersion: UInt8, maxPayload: Int, appVersion: String, deviceName: String) {
        self.protocolVersion = protocolVersion
        self.maxPayload = maxPayload
        self.appVersion = appVersion
        self.deviceName = deviceName
    }
}

/// Flipper'daki bir kategori veritabani (protokol v2)
public struct DbFileInfo: Sendable, Equatable {
    public let category: UInt8
    public let size: UInt32
    public let crc32: UInt32
    public let format: UInt16
    public init(category: UInt8, size: UInt32, crc32: UInt32, format: UInt16) {
        self.category = category; self.size = size; self.crc32 = crc32; self.format = format
    }
}

public func crc32(_ d: Data) -> UInt32 {
    d.withUnsafeBytes { uir_crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, d.count) }
}

public struct IrEvent: Sendable {
    public let decoded: Bool
    public let protocolName: String
    public let address: UInt32
    public let command: UInt32
    public let rawCount: Int
    public init(decoded: Bool, protocolName: String, address: UInt32, command: UInt32, rawCount: Int) {
        self.decoded = decoded
        self.protocolName = protocolName
        self.address = address
        self.command = command
        self.rawCount = rawCount
    }
}

public enum MsgType: UInt8 {
    case hello = 0x01, send = 0x02, sendRaw = 0x03, listen = 0x04
    case fileBegin = 0x05, fileData = 0x06, fileEnd = 0x07, ping = 0x08
    case dbInfo = 0x09, dbRead = 0x0A
    case result = 0x80, helloResp = 0x81, dbInfoResp = 0x82, dbData = 0x83, irEvent = 0x90
}

struct Frame {
    let type: UInt8
    let id: UInt8
    let payload: [UInt8]
}

/// Cerceve kodlama/cozme (C cekirdegi uzerinden)
enum Codec {
    static let maxPayload = 480

    static func encode(type: UInt8, id: UInt8, payload: [UInt8]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: maxPayload + 6)
        let n = payload.withUnsafeBufferPointer { p in
            out.withUnsafeMutableBufferPointer { o in
                uir_cerceve_kodla(type, id, p.baseAddress, UInt16(payload.count), o.baseAddress)
            }
        }
        return Array(out.prefix(n))
    }

    final class Decoder {
        private var state = UirCozucu()
        private var frame = UirCerceve()
        init() { uir_cozucu_sifirla(&state) }
        func reset() { uir_cozucu_sifirla(&state) }
        func feed(_ data: Data) -> [Frame] {
            var frames: [Frame] = []
            for b in data where uir_cozucu_bayt(&state, b, &frame) {
                let n = Int(frame.uzunluk)
                let payload = withUnsafeBytes(of: &frame.yuk) { Array($0.prefix(n)) }
                frames.append(Frame(type: frame.tur, id: frame.id, payload: payload))
            }
            return frames
        }
    }
}

/// Istekleri sirayla calistirmak icin basit asenkron kilit (dur-bekle akisi)
actor RequestGate {
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func acquire() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }
    func release() {
        if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
    }
}

public final class FlipperLink: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    public static let serviceUUID = CBUUID(string: "8FE5B3D5-2E7F-4A98-2A48-7ACC60FE0000")
    public static let rxUUID = CBUUID(string: "19ED82AE-ED21-4C9D-4145-228E62FE0000")  // telefon -> Flipper
    public static let txUUID = CBUUID(string: "19ED82AE-ED21-4C9D-4145-228E61FE0000")  // Flipper -> telefon

    public var namePrefix = "SmartIR"
    public var onEvent: (@Sendable (IrEvent) -> Void)?
    public var onLog: (@Sendable (String) -> Void)?
    public var onDisconnect: (@Sendable () -> Void)?
    public private(set) var deviceName: String?

    private let queue = DispatchQueue(label: "smartir.ble")
    /// Flipper'in izin ekraninda gorunen ad (en fazla 15 ASCII karakter)
    public var clientName = "Smart IR"
    public var tokenStore: TokenStore = KeychainTokenStore()
    public var approvalTimeout: TimeInterval = 60
    /// true: Flipper ekraninda izin bekleniyor, false: sonuclandi
    public var onApprovalPending: (@Sendable (Bool) -> Void)?

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var rxChar: CBCharacteristic?
    private var txChar: CBCharacteristic?
    private let decoder = Codec.Decoder()
    private let gate = RequestGate()
    private var nextId: UInt8 = 1

    private var stateWaiter: CheckedContinuation<Void, Error>?
    private var connectWaiter: CheckedContinuation<Void, Error>?
    private var writeWaiter: CheckedContinuation<Void, Error>?
    /// Baglanti kurulurken: abonelikten once eslesmeyi tamamlatan yazma bekleniyor
    private var securing = false
    private var responseWaiter: (id: UInt8, cont: CheckedContinuation<Frame, Error>)?

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: queue)
    }

    // MARK: - Baglanti

    public func connect(timeout: TimeInterval = 20) async throws {
        try await waitPoweredOn()
        try await withTimeout(timeout, "connect") { [self] in
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                queue.async { [self] in
                    connectWaiter = c
                    log("scanning for '\(namePrefix)…'")
                    central.scanForPeripherals(withServices: nil, options: nil)
                }
            }
        }
    }

    public func disconnect() {
        queue.sync {
            if let p = peripheral { central.cancelPeripheralConnection(p) }
            peripheral = nil
            rxChar = nil
            txChar = nil
        }
    }

    public var isConnected: Bool { queue.sync { rxChar != nil && txChar != nil } }

    private func waitPoweredOn() async throws {
        if queue.sync(execute: { central.state }) == .poweredOn { return }
        try await withTimeout(10, "bluetooth") { [self] in
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                queue.async { [self] in
                    if central.state == .poweredOn { c.resume() } else { stateWaiter = c }
                }
            }
        }
    }

    // MARK: - Komutlar

    /// Kimligini bildirir. Flipper cihazi tanimiyorsa ekraninda izin sorar; onay gelene kadar
    /// HELLO yinelenir. Onayda gelen belirtec saklanir, sonraki baglantilarda sorulmaz.
    public func hello() async throws -> HelloInfo {
        let device = deviceName ?? "SmartIR"
        let deadline = Date().addingTimeInterval(approvalTimeout)
        var asked = false
        defer { if asked { onApprovalPending?(false) } }
        while true {
            let token = tokenStore.token(for: device).flatMap { $0.count == 16 ? [UInt8]($0) : nil }
                ?? [UInt8](repeating: 0, count: 16)
            let name = Array(clientName.utf8.prefix(15))
            let f = try await request(.hello, [UInt8(name.count)] + name + token)
            guard f.type == MsgType.helloResp.rawValue, f.payload.count >= 4 else {
                throw LinkError.badResponse("hello")
            }
            var r = Reader(f.payload)
            let ver = r.u8(), maxp = Int(r.u16()), app = r.str(), dev = r.str()
            let info = HelloInfo(protocolVersion: ver, maxPayload: maxp, appVersion: app, deviceName: dev)
            guard ver >= 3 else { return info }  // eski Flipper uygulamasi: onay adimi yok
            switch r.u8() {
            case 1:
                if f.payload.count - r.i >= 16 { tokenStore.save(Data(f.payload[r.i..<r.i + 16]), for: device) }
                return info
            case 0:
                if !asked { asked = true; onApprovalPending?(true); log("waiting for approval on the Flipper") }
                guard Date() < deadline else { throw LinkError.notApproved }
                try await Task.sleep(nanoseconds: 700_000_000)
            default:
                throw LinkError.notApproved
            }
        }
    }

    public func ping() async throws { _ = try await request(.ping, []) }

    public func send(protocolName: String, address: UInt32, command: UInt32) async throws {
        var p: [UInt8] = [UInt8(protocolName.utf8.count)] + Array(protocolName.utf8)
        p += le32(address) + le32(command)
        _ = try await request(.send, p)
    }

    /// Ham sinyal: en fazla 235 surelik parcalar halinde gonderilir
    public func sendRaw(frequency: UInt32, dutyPercent: UInt8, timings: [UInt16]) async throws {
        precondition(!timings.isEmpty && timings.count <= 1024)
        let parca = (Codec.maxPayload - 9) / 2
        var ofs = 0
        while ofs < timings.count {
            let k = min(parca, timings.count - ofs)
            var p = le32(frequency) + [dutyPercent] + le16(UInt16(timings.count)) + le16(UInt16(ofs))
            for t in timings[ofs..<ofs + k] { p += le16(t) }
            _ = try await request(.sendRaw, p)
            ofs += k
        }
    }

    public func listen(_ on: Bool) async throws { _ = try await request(.listen, [on ? 1 : 0]) }

    /// .ir dosyasini /ext/infrared/<name>.ir olarak yazar; favorite: Flipper'in favorilerine de ekle.
    /// Flipper'in kullandigi gercek adi doner (ad varsa _2 gibi ek alabilir).
    @discardableResult
    public func writeFile(name: String, contents: Data, favorite: Bool = false) async throws -> String {
        let ad = Array(name.utf8.prefix(32))
        _ = try await request(.fileBegin, [UInt8(ad.count)] + ad + [favorite ? 1 : 0])
        var ofs = 0
        let bytes = [UInt8](contents)
        while ofs < bytes.count {
            let k = min(Codec.maxPayload, bytes.count - ofs)
            _ = try await request(.fileData, Array(bytes[ofs..<ofs + k]))
            ofs += k
        }
        let son = try await request(.fileEnd, [])
        if son.payload.count > 3 {
            let n = Int(son.payload[2])
            let ad = String(decoding: son.payload[3..<min(son.payload.count, 3 + n)], as: UTF8.self)
            return ad.hasSuffix(".ir") ? String(ad.dropLast(3)) : ad
        }
        return name
    }

    /// Protokol v2: Flipper'daki kategori veritabanlarinin boyut ve CRC'si
    public func dbInfo() async throws -> [DbFileInfo] {
        let f = try await request(.dbInfo, [])
        guard f.type == MsgType.dbInfoResp.rawValue, !f.payload.isEmpty else { throw LinkError.badResponse("dbInfo") }
        var r = Reader(f.payload)
        let n = Int(r.u8())
        guard f.payload.count >= 1 + n * 11 else { throw LinkError.badResponse("dbInfo length") }
        return (0..<n).map { _ in
            DbFileInfo(category: r.u8(), size: r.u32(), crc32: r.u32(), format: r.u16())
        }
    }

    /// Bir kategori veritabanini indirir; CRC tutmazsa hata verir.
    public func downloadDatabase(_ info: DbFileInfo, progress: (@Sendable (Double) -> Void)? = nil) async throws -> Data {
        var out = Data(capacity: Int(info.size))
        let parca = UInt16(Codec.maxPayload - 4)
        while out.count < Int(info.size) {
            let ofs = UInt32(out.count)
            let f = try await request(.dbRead, [info.category] + le32(ofs) + le16(parca))
            guard f.type == MsgType.dbData.rawValue, f.payload.count > 4 else { throw LinkError.badResponse("dbRead") }
            var r = Reader(f.payload)
            guard r.u32() == ofs else { throw LinkError.badResponse("dbRead offset") }
            out.append(contentsOf: f.payload[4...])
            progress?(Double(out.count) / Double(info.size))
        }
        if out.count > Int(info.size) { out = out.prefix(Int(info.size)) }
        guard crc32(out) == info.crc32 else { throw LinkError.badResponse("database checksum") }
        return out
    }

    // MARK: - Istek / yanit

    private func request(_ type: MsgType, _ payload: [UInt8], timeout: TimeInterval = 6) async throws -> Frame {
        await gate.acquire()
        defer { Task { await gate.release() } }
        guard isConnected else { throw LinkError.notConnected }
        let id: UInt8 = queue.sync {
            let i = nextId
            nextId = nextId == 255 ? 1 : nextId + 1
            return i
        }
        let frame = Codec.encode(type: type.rawValue, id: id, payload: payload)
        let what = "response to 0x\(String(type.rawValue, radix: 16))"
        // Zaman asimi bekleyeni dogrudan sonlandirir: gorev grubu yanit gelmeyen
        // devami beklemeye devam edip sonsuza kadar asili kaliyordu.
        let f: Frame = try await withCheckedThrowingContinuation { (c: CheckedContinuation<Frame, Error>) in
                queue.async { [self] in
                    responseWaiter = (id, c)
                    queue.asyncAfter(deadline: .now() + timeout) { [self] in
                        if let w = responseWaiter, w.id == id { responseWaiter = nil; w.cont.resume(throwing: LinkError.timeout(what)) }
                    }
                    Task { [self] in
                        do { try await self.write(frame) } catch {
                            self.queue.async { [self] in
                                if let w = responseWaiter, w.id == id { responseWaiter = nil; w.cont.resume(throwing: error) }
                            }
                        }
                    }
                }
        }
        if f.type == MsgType.result.rawValue {
            guard f.payload.count >= 2 else { throw LinkError.badResponse("result") }
            if f.payload[1] != 0 { throw LinkError.status(request: f.payload[0], code: f.payload[1]) }
        }
        return f
    }

    private func write(_ bytes: [UInt8]) async throws {
        guard let p = queue.sync(execute: { peripheral }), let rx = queue.sync(execute: { rxChar }) else {
            throw LinkError.notConnected
        }
        // .withResponse uzunlugu (512) uzun/hazirlanmis yazma demek; Flipper'daki RX
        // karakteristigi en fazla 243 bayt aliyor. Tek pakete sigan boyutta yaz.
        let mtu = min(243, max(20, p.maximumWriteValueLength(for: .withoutResponse)))
        var ofs = 0
        while ofs < bytes.count {
            let chunk = Data(bytes[ofs..<min(bytes.count, ofs + mtu)])
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                queue.async { [self] in
                    writeWaiter = c
                    p.writeValue(chunk, for: rx, type: .withResponse)
                }
            }
            ofs += chunk.count
        }
    }

    // MARK: - CoreBluetooth

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            stateWaiter?.resume(); stateWaiter = nil
        case .unauthorized:
            stateWaiter?.resume(throwing: LinkError.bluetoothUnavailable("unauthorized")); stateWaiter = nil
        case .poweredOff, .unsupported:
            stateWaiter?.resume(throwing: LinkError.bluetoothUnavailable("off")); stateWaiter = nil
        default: break
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                               advertisementData: [String: Any], rssi: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        guard name.hasPrefix(namePrefix), peripheral == nil else { return }
        log("found \(name) rssi \(rssi), connecting")
        deviceName = name
        peripheral = p
        central.stopScan()
        p.delegate = self
        central.connect(p, options: nil)
    }

    public func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        log("connected, discovering services")
        p.discoverServices([Self.serviceUUID])
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        fail(error ?? LinkError.notConnected)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        securing = false
        log("disconnected \(error.map { "(\($0.localizedDescription))" } ?? "")")
        peripheral = nil
        rxChar = nil
        txChar = nil
        decoder.reset()
        fail(LinkError.notConnected)
        onDisconnect?()
    }

    public func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
            return fail(LinkError.badResponse("serial service missing"))
        }
        p.discoverCharacteristics([Self.rxUUID, Self.txUUID], for: s)
    }

    public func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        rxChar = s.characteristics?.first { $0.uuid == Self.rxUUID }
        txChar = s.characteristics?.first { $0.uuid == Self.txUUID }
        guard txChar != nil, let rx = rxChar else { return fail(LinkError.badResponse("characteristics missing")) }
        // Once korumali RX'e bir PING yaz: eslesme (gerekirse) burada tamamlanir. Abonelik
        // eslesmeden once yapilirsa Flipper eslesmede onu sifirliyor ve bildirimler gelmiyor
        // (her baglantida yeniden eslesen Apple Watch'ta hic yanit alinamiyordu).
        securing = true
        log("securing link")
        p.writeValue(Data(Codec.encode(type: MsgType.ping.rawValue, id: 0, payload: [])), for: rx, type: .withResponse)
    }

    public func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        if let error { return fail(error) }
        log("subscribed, link ready")
        connectWaiter?.resume(); connectWaiter = nil
    }

    public func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if securing {
            securing = false
            if let error { return fail(error) }
            guard let tx = txChar else { return fail(LinkError.badResponse("characteristics missing")) }
            p.setNotifyValue(true, for: tx)
            return
        }
        let w = writeWaiter
        writeWaiter = nil
        if let error { w?.resume(throwing: error) } else { w?.resume() }
    }

    public func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard c.uuid == Self.txUUID, let v = c.value else { return }
        for f in decoder.feed(v) {
            if f.type == MsgType.irEvent.rawValue {
                if let e = Self.parseEvent(f.payload) { onEvent?(e) }
            } else if let w = responseWaiter, w.id == f.id {
                responseWaiter = nil
                w.cont.resume(returning: f)
            } else {
                log("unexpected frame type 0x\(String(f.type, radix: 16)) id \(f.id)")
            }
        }
    }

    // MARK: - Yardimcilar

    private func fail(_ e: Error) {
        connectWaiter?.resume(throwing: e); connectWaiter = nil
        writeWaiter?.resume(throwing: e); writeWaiter = nil
        if let w = responseWaiter { responseWaiter = nil; w.cont.resume(throwing: e) }
    }

    private func log(_ s: String) { onLog?(s) }

    static func parseEvent(_ p: [UInt8]) -> IrEvent? {
        var r = Reader(p)
        guard !p.isEmpty else { return nil }
        if r.u8() == 1 {
            let name = r.str()
            return IrEvent(decoded: true, protocolName: name, address: r.u32(), command: r.u32(), rawCount: 0)
        }
        return IrEvent(decoded: false, protocolName: "", address: 0, command: 0, rawCount: Int(r.u16()))
    }

    private func withTimeout<T: Sendable>(_ s: TimeInterval, _ what: String,
                                          _ op: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { g in
            g.addTask { try await op() }
            g.addTask {
                try await Task.sleep(nanoseconds: UInt64(s * 1e9))
                throw LinkError.timeout(what)
            }
            defer { g.cancelAll() }
            guard let v = try await g.next() else { throw LinkError.timeout(what) }
            return v
        }
    }
}

func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
func le32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * $0)) & 0xFF) } }

struct Reader {
    let b: [UInt8]
    var i = 0
    init(_ b: [UInt8]) { self.b = b }
    mutating func u8() -> UInt8 { i < b.count ? { defer { i += 1 }; return b[i] }() : 0 }
    mutating func u16() -> UInt16 { UInt16(u8()) | UInt16(u8()) << 8 }
    mutating func u32() -> UInt32 { UInt32(u16()) | UInt32(u16()) << 16 }
    mutating func str() -> String {
        let n = Int(u8())
        let s = String(decoding: b[min(i, b.count)..<min(i + n, b.count)], as: UTF8.self)
        i += n
        return s
    }
}
