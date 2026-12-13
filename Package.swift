// swift-tools-version:5.9
import Foundation
import PackageDescription

var targets: [Target] = [
    .executableTarget(
        name: "PlainNotch",
        path: "Sources/PlainNotch"
    ),
]
// The CLI compiles a copy without the tests, and Swift refuses a target whose folder is missing.
if FileManager.default.fileExists(atPath: Context.packageDirectory + "/Tests/PlainNotchTests") {
    targets.append(.testTarget(name: "PlainNotchTests", dependencies: ["PlainNotch"]))
}

let package = Package(
    name: "PlainNotch",
    platforms: [.macOS(.v14)],
    targets: targets
)
