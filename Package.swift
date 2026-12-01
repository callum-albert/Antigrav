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
    targets: [
        .executableTarget(
            name: "Antigrav",
            path: "Sources/Antigrav",
            resources: [
                .copy("Resources/chat.html")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
