// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GameBots",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "GameBots", targets: ["GameBots"])],
    dependencies: [.package(path: "../GameCore")],
    targets: [
        .target(name: "GameBots", dependencies: ["GameCore"]),
        .testTarget(name: "GameBotsTests", dependencies: ["GameBots"]),
    ]
)
