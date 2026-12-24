// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchForge",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "NotchForge", targets: ["NotchForge"]),
        .library(name: "NotchForgeCore", targets: ["NotchForgeCore"])
    ],
    targets: [
        .target(
            name: "NotchForgeCore",
            path: "Sources/NotchForgeCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "NotchForge",
            dependencies: ["NotchForgeCore"],
            path: "Sources/NotchForge",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Vision"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("ScreenCaptureKit")
            ]
        ),
        .testTarget(
            name: "NotchForgeTests",
            dependencies: ["NotchForgeCore"],
            path: "Tests/NotchForgeTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
