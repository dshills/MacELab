// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacELab",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "MacELab", targets: ["MacELab"])
    ],
    targets: [
        .executableTarget(
            name: "MacELab",
            path: "Sources/MacELab",
            resources: [
                .copy("Resources/example-thumbnails.json")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "MacELabTests",
            dependencies: ["MacELab"],
            path: "Tests/MacELabTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
