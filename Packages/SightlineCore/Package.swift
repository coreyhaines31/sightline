// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SightlineCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SightlineCore", targets: ["SightlineCore"])
    ],
    targets: [
        .target(name: "SightlineCore"),
        .testTarget(name: "SightlineCoreTests", dependencies: ["SightlineCore"])
    ]
)
