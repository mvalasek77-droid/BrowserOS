// swift-tools-version:5.9
// Lets the platform-independent detection logic (AIShield/Core) be built and tested
// with `swift test` on macOS or Linux, without Xcode or a simulator.
import PackageDescription

let package = Package(
    name: "AIShieldCore",
    targets: [
        .target(name: "AIShieldCore", path: "AIShield/Core"),
        .testTarget(name: "AIShieldCoreTests", dependencies: ["AIShieldCore"], path: "Tests/AIShieldCoreTests"),
    ]
)
