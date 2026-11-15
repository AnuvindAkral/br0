// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VoiceForge",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "VoiceForge", targets: ["VoiceForge"]),
    ],
    targets: [
        .executableTarget(
            name: "VoiceForge",
            path: "Sources/VoiceForge",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
    ]
)
