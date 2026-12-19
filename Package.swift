// swift-tools-version:5.9
// Smart IR Remote — telefon/Mac tarafi: C cekirdek (veritabani, kodlayici, protokol) + Swift BLE istemcisi.
import PackageDescription

let package = Package(
    name: "SmartIRKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "SmartIRKit", targets: ["SmartIRKit"]),
        .executable(name: "smartir", targets: ["smartir-cli"]),
    ],
    targets: [
        // Flipper uygulamasiyla ayni C kaynaklari (Flipper'a bagimli degiller)
        .target(
            name: "CUIR",
            path: ".",
            sources: ["uir_db.c", "uir_kod.c", "uir_proto.c"],
            publicHeadersPath: "apple/CUIR/include"
        ),
        .target(name: "SmartIRKit", dependencies: ["CUIR"], path: "apple/SmartIRKit"),
        .executableTarget(name: "smartir-cli", dependencies: ["SmartIRKit"], path: "apple/smartir-cli"),
        .testTarget(name: "SmartIRKitTests", dependencies: ["SmartIRKit"], path: "apple/SmartIRKitTests"),
    ]
)
