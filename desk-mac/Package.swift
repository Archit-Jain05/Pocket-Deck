// swift-tools-version: 6.0
import PackageDescription

/// Desk for macOS: the menu-bar program the phone controls the Mac through.
/// `DeskCore` is the platform-neutral part (protocol, pairing, the hub);
/// `Desk` is the app itself. Build the .app with ./build-app.sh.
let package = Package(
    name: "DeskMac",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DeskCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "Desk", dependencies: ["DeskCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "DeskCoreTests", dependencies: ["DeskCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
