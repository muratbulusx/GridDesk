// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "GridDesk",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "GridDesk", targets: ["GridDesk"]),
        .library(name: "GridDeskCore", targets: ["GridDeskCore"]),
    ],
    targets: [
        .target(name: "GridDeskCore"),
        .executableTarget(name: "GridDesk", dependencies: ["GridDeskCore"]),
        .testTarget(name: "GridDeskCoreTests", dependencies: ["GridDeskCore"]),
    ]
)
