// swift-tools-version:5.9
// Lets the platform-independent detection logic (AIShield/Core) be built and tested
// with `swift test` on macOS or Linux, without Xcode or a simulator.
import PackageDescription

let package = Package(
    name: "AIShieldCore",
    // `formatted(date:time:)` and the rest of the Core code need macOS 12+; the app targets
    // iOS 17+. Without this the macOS `swift test` build defaults to macOS 10.13 and fails.
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .target(name: "AIShieldCore", path: "AIShield/Core"),
        .testTarget(name: "AIShieldCoreTests", dependencies: ["AIShieldCore"], path: "Tests/AIShieldCoreTests"),
    ]
)
