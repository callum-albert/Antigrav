// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Antigrav",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "Antigrav", targets: ["Antigrav"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-markdown.git", from: "0.4.0"),
        .package(url: "https://github.com/mgriebling/SwiftMath.git", from: "1.7.0")
    ],
    targets: [
        .executableTarget(
            name: "Antigrav",
            dependencies: [
                .product(name: "Markdown", package: "swift-markdown"),
                .product(name: "SwiftMath", package: "SwiftMath")
            ],
            path: "Sources/Antigrav",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
