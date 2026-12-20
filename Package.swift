// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Bezel",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "Bezel", targets: ["Bezel"]),
    ],
    targets: [
        .target(name: "BezelCore"),
        .executableTarget(name: "Bezel", dependencies: ["BezelCore"]),
        .testTarget(name: "BezelCoreTests", dependencies: ["BezelCore"]),
    ]
)
