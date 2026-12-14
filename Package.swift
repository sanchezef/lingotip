// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LingoTip",
    platforms: [.macOS(.v11)],
    products: [
        .executable(name: "lingotip", targets: ["LingoTip"]),
    ],
    targets: [
        .executableTarget(name: "LingoTip"),
        .testTarget(name: "LingoTipTests", dependencies: ["LingoTip"]),
    ]
)
