// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PulsoCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PulsoCore", targets: ["PulsoCore"]),
    ],
    targets: [
        .target(name: "PulsoCore"),
        .testTarget(name: "PulsoCoreTests", dependencies: ["PulsoCore"]),
    ]
)
