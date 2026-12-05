// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Tickdial",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Tickdial", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "TickdialTests", dependencies: ["Tickdial"],
                    swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
