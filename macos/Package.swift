// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "NotchRelayApp",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .executable(name: "NotchRelayApp", targets: ["NotchRelayApp"])
    ],
    targets: [
        .executableTarget(
            name: "NotchRelayApp",
            path: "Sources/NotchRelayApp"
        )
    ]
)
