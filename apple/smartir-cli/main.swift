// Mac'ten Flipper "Telefon baglantisi"ni sinamak icin komut satiri araci.
// Kullanim: smartir <komut> [arguman]
//   hello                      surum ve cihaz adi
//   ping                       gidis-donus
//   send <proto> <adres> <komut>   ornek: send NEC 0x04 0x08
//   raw                        kucuk bir ham sinyal (NEC 04/08 zamanlamasi)
//   listen <saniye>            dinle, cozulen sinyalleri yaz
//   file <ad>                  ornek .ir dosyasi yaz
//   all                        hepsini sirayla dene
import Foundation
import SmartIRKit

func hexOrDec(_ s: String) -> UInt32 {
    s.lowercased().hasPrefix("0x") ? UInt32(s.dropFirst(2), radix: 16) ?? 0 : UInt32(s) ?? 0
}

func necTimings(address: UInt8, command: UInt8) -> [UInt16] {
    var t: [UInt16] = [9000, 4500]
    for b in [address, ~address, command, ~command] {
        for i in 0..<8 { t += [560, (b >> i) & 1 == 1 ? 1690 : 560] }
    }
    return t + [560]
}

setvbuf(stdout, nil, _IOLBF, 0)
let args = Array(CommandLine.arguments.dropFirst())
let komut = args.first ?? "all"
let link = FlipperLink()
link.clientName = "Mac test"
link.tokenStore = FileTokenStore(directory: FileManager.default
    .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("smartir-cli"))
link.onLog = { print("· \($0)") }
link.onEvent = { e in
    print(e.decoded ? "IR \(e.protocolName) addr 0x\(String(e.address, radix: 16)) cmd 0x\(String(e.command, radix: 16))"
                    : "IR raw (\(e.rawCount) timings)")
}

func run() async -> Int32 {
    do {
        try await link.connect()
        func zamanla(_ ad: String, _ op: () async throws -> Void) async throws {
            let t0 = Date()
            try await op()
            print(String(format: "✓ %@ (%.0f ms)", ad, Date().timeIntervalSince(t0) * 1000))
        }
        do {  // her komuttan once kimlik: onaysiz cihaz komut gonderemez
            if komut == "onaysiz" {
                do { try await link.ping(); try await link.send(protocolName: "NEC", address: 4, command: 8); print("✗ onaysiz komut kabul edildi") }
                catch { print("✓ onaysiz komut reddedildi: \(error)") }
                link.disconnect(); return 0
            }
            let h = try await link.hello()
            print("✓ hello: protocol v\(h.protocolVersion), app \(h.appVersion), device \(h.deviceName), max payload \(h.maxPayload)")
        }
        if komut == "ping" || komut == "all" { try await zamanla("ping") { try await link.ping() } }
        if komut == "send" || komut == "all" {
            let p = args.count > 3 ? args[1] : "NEC"
            let a = args.count > 3 ? hexOrDec(args[2]) : 0x04
            let c = args.count > 3 ? hexOrDec(args[3]) : 0x08
            try await zamanla("send \(p) \(a)/\(c)") { try await link.send(protocolName: p, address: a, command: c) }
        }
        if komut == "raw" || komut == "all" {
            let t = necTimings(address: 0x04, command: 0x08)
            try await zamanla("raw \(t.count) timings") { try await link.sendRaw(frequency: 38000, dutyPercent: 33, timings: t) }
            let uzun = (0..<600).map { UInt16($0 % 2 == 0 ? 560 : 1690) }
            try await zamanla("raw \(uzun.count) timings (3 chunks)") { try await link.sendRaw(frequency: 38000, dutyPercent: 33, timings: uzun) }
        }
        if komut == "file" || komut == "all" {
            let ad = args.count > 1 && komut == "file" ? args[1] : "smartir_test"
            let ir = "Filetype: IR signals file\nVersion: 1\n#\nname: Power\ntype: parsed\nprotocol: NEC\naddress: 04 00 00 00\ncommand: 08 00 00 00\n"
            let fav = args.contains("fav")
            try await zamanla("file \(ad)\(fav ? " + favorite" : "")") {
                let gercek = try await link.writeFile(name: ad, contents: Data(ir.utf8), favorite: fav)
                print("  Flipper'daki ad: \(gercek).ir")
            }
        }
        if komut == "listen" {
            let s = args.count > 1 ? Double(args[1]) ?? 10 : 10
            try await link.listen(true)
            print("listening \(Int(s)) s — press a remote at the Flipper")
            try await Task.sleep(nanoseconds: UInt64(s * 1e9))
            try await link.listen(false)
        }
        if komut == "db" {
            let bilgi = try await link.dbInfo()
            for b in bilgi { print("  kategori \(b.category): \(b.size) bayt, crc \(String(b.crc32, radix: 16)), bicim v\(b.format)") }
            let k = args.count > 1 ? Int(args[1]) ?? 0 : 0
            if let b = bilgi.first(where: { Int($0.category) == k }) {
                var d = Data()
                try await zamanla("db indir kategori \(k) (\(b.size) bayt)") { d = try await link.downloadDatabase(b) }
                if args.count > 2 { try d.write(to: URL(fileURLWithPath: args[2])) }
            }
        }
        if komut == "bad" {  // hata yollari
            do { try await link.send(protocolName: "Yok", address: 0, command: 0) } catch { print("✓ unknown protocol rejected: \(error)") }
        }
        link.disconnect()
        return 0
    } catch {
        print("✗ \(error)")
        link.disconnect()
        return 1
    }
}

let sonuc = await run()
exit(sonuc)
