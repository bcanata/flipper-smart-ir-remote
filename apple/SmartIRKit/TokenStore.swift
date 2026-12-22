import Foundation
import Security

/// Flipper'in onay sonrasi verdigi 16 baytlik belirtecin saklandigi yer (Flipper adina gore)
public protocol TokenStore: Sendable {
    func token(for device: String) -> Data?
    func save(_ token: Data, for device: String)
}

/// iPhone ve Apple Watch: Anahtar Zinciri, yalniz bu cihazda
public struct KeychainTokenStore: TokenStore {
    public init() {}

    private func query(_ device: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "dev.canata.smartir.flipper",
         kSecAttrAccount as String: device]
    }

    public func token(for device: String) -> Data? {
        var q = query(device)
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    public func save(_ token: Data, for device: String) {
        SecItemDelete(query(device) as CFDictionary)
        var q = query(device)
        q[kSecValueData as String] = token
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}

/// Test araci: duz dosya
public struct FileTokenStore: TokenStore {
    let dir: URL
    public init(directory: URL) {
        dir = directory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    private func url(_ d: String) -> URL { dir.appendingPathComponent(d.filter { $0.isLetter || $0.isNumber } + ".token") }
    public func token(for device: String) -> Data? { try? Data(contentsOf: url(device)) }
    public func save(_ token: Data, for device: String) { try? token.write(to: url(device), options: .atomic) }
}
