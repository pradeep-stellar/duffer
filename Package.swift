// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Duffer",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "DufferCore",
            targets: ["DufferCore"]
        ),
        .executable(
            name: "DufferApp",
            targets: ["DufferApp"]
        )
    ],
    targets: [
        .target(
            name: "DufferCore",
            path: "Sources/DufferCore"
        ),
        .executableTarget(
            name: "DufferApp",
            dependencies: ["DufferCore"],
            path: "Sources/DufferApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuickLookUI"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("PDFKit"),
                .linkedFramework("AVKit")
            ]
        ),
        .testTarget(
            name: "DufferCoreTests",
            dependencies: ["DufferCore"],
            path: "Tests/DufferCoreTests"
        )
    ]
)
