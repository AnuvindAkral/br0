// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "br0",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "br0", targets: ["br0"]),
    ],
    targets: [
        .executableTarget(
            name: "br0",
            path: "Sources/VoiceForge",
            resources: [.process("Resources")],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .testTarget(name: "VoiceForgeTests", dependencies: ["VoiceForge"]),
    ]
)
