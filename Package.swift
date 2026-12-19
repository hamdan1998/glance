// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Glance",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Glance", targets: ["Glance"])
    ],
    targets: [
        .target(
            name: "GlanceCore",
            path: "Sources/GlanceCore",
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("VideoToolbox"),
                .linkedFramework("Vision"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("Metal"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "Glance",
            dependencies: ["GlanceCore"],
            path: "Sources/GlanceApp",
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("Metal")
            ]
        ),
        .testTarget(
            name: "GlanceCoreTests",
            dependencies: ["GlanceCore"],
            path: "Tests/GlanceCoreTests"
        )
    ]
)
