// swift-tools-version: 6.0
import PackageDescription

// Host-side verification only. The app is built with OmiBench.xcodeproj.
let package = Package(
    name: "BenchCore",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/alta/swift-opus.git",
                 revision: "6f3cb6bd3ffed1fe5f06d00a962d5c191a50daf8")
    ],
    targets: [
        .target(name: "BenchCore", dependencies: [.product(name: "Copus", package: "swift-opus")],
                path: ".", exclude: ["Tests", "App", "Mac", "Models", "OmiBench.xcodeproj", "Info.plist", "OmiBench.entitlements", "README.md", "AGENTS.md", "ROADMAP.md", "JOURNAL.md", "install.sh", "Licenses", "Fixtures"],
                sources: ["BLE", "Storage", "Audio"]),
        .testTarget(name: "BenchCoreTests", dependencies: ["BenchCore"], path: "Tests")
    ],
    swiftLanguageModes: [.v5]
)
