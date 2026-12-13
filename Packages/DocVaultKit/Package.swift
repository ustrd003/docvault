// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DocVaultKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "DocVaultCore", targets: ["DocVaultCore"]),
        .library(name: "DocVaultServices", targets: ["DocVaultServices"]),
        .executable(name: "docvault-ai-diagnostic", targets: ["DocVaultAIDiagnostic"]),
        .executable(name: "docvault-enex-import", targets: ["DocVaultENEXImport"])
    ],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .target(name: "DocVaultCore", resources: [.process("Resources")]),
        .target(name: "DocVaultServices", dependencies: ["DocVaultCore", "CSQLite"]),
        .executableTarget(name: "DocVaultAIDiagnostic", dependencies: ["DocVaultCore", "DocVaultServices"]),
        .executableTarget(name: "DocVaultENEXImport", dependencies: ["DocVaultCore", "DocVaultServices"]),
        .testTarget(name: "DocVaultCoreTests", dependencies: ["DocVaultCore"]),
        .testTarget(name: "DocVaultServicesTests", dependencies: ["DocVaultCore", "DocVaultServices"])
    ]
)
