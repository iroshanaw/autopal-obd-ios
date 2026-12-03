// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AutopalCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "AutopalCore",
            targets: ["AutopalCore"]
        )
    ],
    targets: [
        .target(
            name: "AutopalCore",
            dependencies: [],
            path: "Sources/AutopalCore",
            // Shared with Android byte for byte: readings.json, ble_candidates.json, profiles/ (CAPABILITY-MODEL §3, §6, §7).
            resources: [
                .copy("Resources/readings.json"),
                .copy("Resources/ble_candidates.json"),
                .copy("Resources/profiles")
            ]
        ),
        .testTarget(
            name: "AutopalCoreTests",
            dependencies: ["AutopalCore"],
            path: "Tests/AutopalCoreTests",
            resources: [
                .copy("Resources")
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
