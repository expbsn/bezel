// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Bezel",
    platforms: [.macOS(.v13), .iOS(.v17)],
    products: [
        .executable(name: "Bezel", targets: ["Bezel"]),
        .library(name: "BezelCore", targets: ["BezelCore"]),
    ],
    targets: [
        .target(name: "BezelCore"),
        .executableTarget(name: "Bezel", dependencies: ["BezelCore"]),
        .testTarget(name: "BezelCoreTests", dependencies: ["BezelCore"]),
    ]
)
