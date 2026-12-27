import XCTest
@testable import SmartIRKit

final class IrDatabaseTests: XCTestCase {
    static let files = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("files")

    func db(_ c: DeviceCategory) throws -> IrDatabase {
        try IrDatabase(url: Self.files.appendingPathComponent(c.fileName), category: c)
    }

    func testAllCategoriesOpen() throws {
        for c in DeviceCategory.allCases {
            let d = try db(c)
            XCTAssertGreaterThan(d.brands.count, 50, c.rawValue)
            XCTAssertFalse(d.scanList(testKey: .power).isEmpty, c.rawValue)
            let names = d.brands.map(\.name)
            XCTAssertEqual(names, names.sorted { $0.caseInsensitiveCompare($1) != .orderedDescending }, c.rawValue)
        }
    }

    func testTvBrandsMatchKnownFamilies() throws {
        let d = try db(.tv)
        XCTAssertEqual(d.brands.count, 218)
        func first(_ name: String) -> IrSignal? {
            let b = d.brands.first { $0.name == name }!
            return d.codes(of: b).first.flatMap { d.testSignal($0, .power) }
        }
        XCTAssertEqual(first("Samsung"), .parsed(protocolName: "Samsung32", address: 7, command: 2))
        if case let .parsed(p, a, _) = first("LG") { XCTAssertEqual(p, "NEC"); XCTAssertEqual(a, 4) } else { XCTFail() }
        if case let .parsed(p, a, _) = first("Sony") { XCTAssertEqual(p, "SIRC"); XCTAssertEqual(a, 1) } else { XCTFail() }
    }

    func testRemoteAndIrFile() throws {
        let d = try db(.tv)
        let vestel = d.scanList(testKey: .power).first!   // RC5/01 (Vestel ailesi)
        let r = d.remote(for: vestel)
        XCTAssertTrue(r.buttons.contains { $0.name == "Power" })
        XCTAssertEqual(r.buttons.first { $0.name == "Power" }?.signal, .parsed(protocolName: "RC5", address: 1, command: 0x0C))
        let text = IrFile.text(for: r)
        XCTAssertTrue(text.hasPrefix("Filetype: IR signals file\nVersion: 1\n"))
        XCTAssertTrue(text.contains("name: Power\ntype: parsed\nprotocol: RC5\naddress: 01 00 00 00\ncommand: 0C 00 00 00\n"))
        // ham set kumandasi
        let ham = d.scanList(testKey: .power).first { if case .rawSet = $0 { return true }; return false }!
        let hr = d.remote(for: ham)
        XCTAssertFalse(hr.buttons.isEmpty)
        if case let .raw(f, _, t) = hr.buttons[0].signal { XCTAssertGreaterThan(f, 30000); XCTAssertGreaterThan(t.count, 4) } else { XCTFail() }
    }

    func testIdentifyLookup() throws {
        let d = try db(.tv)
        XCTAssertNotNil(d.family(protocolName: "NEC", address: 4, command: 8))
        XCTAssertNil(d.family(protocolName: "NEC", address: 0x1234_5678, command: 0))
    }

    /// Ayni kod bir kez denenir ve atlanan her kumandaya listeden ulasilir (Flipper: 94 Power adimi)
    func testHeaterCodesAreSentOnce() throws {
        let d = try db(.heater)
        XCTAssertEqual(d.scanList(testKey: .power).count, 94)
        for key in TestKey.allCases {
            let list = d.scanList(testKey: key)
            var reached = Set<CodeRef>()
            for c in list {
                let same = d.remotes(sharing: c, testKey: key)
                XCTAssertTrue(same.contains(c))
                XCTAssertEqual(same.filter { list.contains($0) }.count, 1, d.title(of: c))
                reached.formUnion(same)
            }
            let all = (0..<d.familyCount).map { CodeRef.family($0) } + (0..<d.rawSetCount).map { CodeRef.rawSet($0) }
            for c in all where d.testSignal(c, key) != nil { XCTAssertTrue(reached.contains(c), d.title(of: c)) }
        }
        let lasko = d.brands.first { $0.name == "Lasko" }!
        XCTAssertEqual(d.scanList(brand: lasko, testKey: .mute).count, 4)
        let tv = try db(.tv), c = tv.scanList(testKey: .power)[0]
        XCTAssertEqual(tv.remotes(sharing: c, testKey: .power), [c])
    }

    func testSafeName() {
        XCTAssertEqual(IrFile.safeName("Grundig TV/2024 ü"), "GrundigTV2024")
    }
}
