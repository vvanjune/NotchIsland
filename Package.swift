// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchIsland",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "NotchIslandCore", targets: ["NotchIslandCore"]),
        .executable(name: "NotchIsland", targets: ["NotchIsland"])
    ],
    targets: [
        .target(
            name: "NotchIslandCore",
            path: "Sources/NotchIslandCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Combine"),
                .linkedFramework("Quartz"),
                .linkedFramework("UniformTypeIdentifiers"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("CryptoKit")
            ]
        ),
        .executableTarget(
            name: "NotchIsland",
            dependencies: ["NotchIslandCore"],
            path: "Sources/NotchIsland"
        ),
        .testTarget(
            name: "NotchIslandCoreTests",
            dependencies: ["NotchIslandCore"],
            path: "Tests/NotchIslandCoreTests"
        )
    ]
)
