// swift-tools-version: 6.0
// Compila sem Xcode, só com as Command Line Tools: ./build.sh monta e abre o Disk Lens.app.
import PackageDescription

let package = Package(
    name: "DiskLens",
    platforms: [.macOS("26.0")],
    targets: [
        // Regras e modelos, sem interface: é o que os testes cobrem.
        .target(name: "DiskLensCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "DiskLens", dependencies: ["DiskLensCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        // Ponte MCP: só repassa pedidos ao app.
        .executableTarget(name: "disk-lens-mcp", dependencies: ["DiskLensCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "DiskLensCoreTests", dependencies: ["DiskLensCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
