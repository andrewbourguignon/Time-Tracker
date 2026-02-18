// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TimeTracker",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "TimeTracker", targets: ["TimeTracker"])
    ],
    targets: [
        .executableTarget(
            name: "TimeTracker"
        )
    ]
)
