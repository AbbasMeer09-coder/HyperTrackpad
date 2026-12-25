// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "HyperTrackpad",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "HyperTrackpad", targets: ["HyperTrackpad"])
    ],
    targets: [
        .executableTarget(
            name: "HyperTrackpad",
            path: "Sources/HyperTrackpad",
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("ApplicationServices")
            ]
        )
    ]
)
