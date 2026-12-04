// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PMCore",
    defaultLocalization: "zh-Hans",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "PMCore", targets: ["PMCore"]),
    ],
    targets: [
        .target(name: "PMCore"),
        .testTarget(name: "PMCoreTests", dependencies: ["PMCore"]),
    ]
)
