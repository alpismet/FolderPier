// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FolderPier",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "PierCore"),
        .executableTarget(name: "PierCLI", dependencies: ["PierCore"]),
        .executableTarget(
            name: "FolderPier",
            dependencies: ["PierCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "PierCoreTests", dependencies: ["PierCore"])
    ]
)
