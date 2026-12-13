// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PlainNotch",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "PlainNotch",
            path: "Sources/PlainNotch"
        ),
        .testTarget(
            name: "PlainNotchTests",
            dependencies: ["PlainNotch"]
        ),
    ]
)
