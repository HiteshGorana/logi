// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LogidSettings",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "LogidSettings",
            path: "Sources/LogidSettings"
        )
    ]
)
