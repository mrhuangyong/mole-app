// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MoleDesktop",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "MoleKit",
            path: "Sources/MoleKit"
        ),
        .executableTarget(
            name: "MoleApp",
            dependencies: ["MoleKit"],
            path: "Sources/MoleApp"
        ),
        .executableTarget(
            name: "mole-tool",
            dependencies: ["MoleKit"],
            path: "Sources/mole-tool"
        ),
        .testTarget(
            name: "MoleKitTests",
            dependencies: ["MoleKit"],
            path: "Tests/MoleKitTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)