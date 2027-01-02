// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "StarDash",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "ShelfSession"),
        .executableTarget(name: "StarDash", dependencies: ["ShelfSession"])
    ]
)
