// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PermLaunch",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "PermLaunch", targets: ["PermLaunch"])
    ],
    targets: [
        .target(
            name: "GanMacroCore",
            path: "Sources/GanMacroCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "PermLaunch",
            dependencies: ["GanMacroCore"],
            path: "Sources/GanMacro",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "GanMacroCoreTests",
            dependencies: ["GanMacroCore"],
            path: "Tests/GanMacroCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
