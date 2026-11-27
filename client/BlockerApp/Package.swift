// swift-tools-version: 5.9
import PackageDescription

var products: [Product] = [.library(name: "BlockerCore", targets: ["BlockerCore"])]
var targets: [Target] = [
    .target(name: "BlockerCore"),
    .testTarget(name: "BlockerCoreTests", dependencies: ["BlockerCore"]),
]
#if os(macOS)
products.append(.executable(name: "BlockerApp", targets: ["BlockerApp"]))
targets.append(.executableTarget(name: "BlockerApp", dependencies: ["BlockerCore"]))
targets.append(.testTarget(name: "BlockerAppTests", dependencies: ["BlockerApp", "BlockerCore"]))
#endif

let package = Package(name: "Blocker", platforms: [.macOS(.v13)], products: products, targets: targets)
