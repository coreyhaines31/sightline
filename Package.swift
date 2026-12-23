// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Sightline",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "PrompterCore"),
        .executableTarget(name: "Sightline", dependencies: ["PrompterCore"]),
        .testTarget(name: "PrompterCoreTests", dependencies: ["PrompterCore"]),
    ],
    swiftLanguageModes: [.v5]
)
