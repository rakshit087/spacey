// swift-tools-version: 6.0
import Foundation
import PackageDescription

// The Rust core (core/) is built by scripts/build-core.sh into a universal static library.
// When it is missing, CSpaceyCore compiles a stub instead, so the app still builds.
let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let coreLibDir = "\(packageDir)/core/target/universal"
let hasCore = FileManager.default.fileExists(atPath: "\(coreLibDir)/libspacey_core.a")

let package = Package(
    name: "Spacey",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Spacey", targets: ["Spacey"]),
        .library(name: "SpaceyKit", targets: ["SpaceyKit"]),
    ],
    dependencies: [
        // In-app updates. Pinned exactly: the bundled framework and the appcast tools
        // (generate_keys, generate_appcast) must come from the same release.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(
            name: "CSpaceyCore",
            cSettings: hasCore ? [] : [.define("SPACEY_CORE_STUB")],
            linkerSettings: hasCore
                ? [.unsafeFlags(["-L\(coreLibDir)"]), .linkedLibrary("spacey_core")]
                : []
        ),
        .target(name: "SpaceyKit", dependencies: ["CSpaceyCore"]),
        // Linker flags as in Cove: record SDK 26 so macOS 26 draws Liquid Glass, and find
        // Sparkle.framework in Contents/Frameworks.
        .executableTarget(
            name: "Spacey",
            dependencies: ["SpaceyKit", .product(name: "Sparkle", package: "Sparkle")],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "macos",
                                           "-Xlinker", "14.0", "-Xlinker", "26.0",
                                           "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "SpaceyKitTests", dependencies: ["SpaceyKit"]),
    ],
    swiftLanguageModes: [.v5]
)
