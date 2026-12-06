// swift-tools-version: 6.0
// ScreenLightCore: platform-independent domain, gesture, controller and persistence logic.
// Tested on macOS with `swift test`; consumed by the iOS app target in ScreenLight.xcodeproj.
import PackageDescription

let package = Package(
    name: "ScreenLightCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ScreenLightCore", targets: ["ScreenLightCore"])
    ],
    targets: [
        .target(name: "ScreenLightCore"),
        .testTarget(name: "ScreenLightCoreTests", dependencies: ["ScreenLightCore"])
    ]
)
