// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SStatMenu",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "SStatMenu", targets: ["SStatMenu"])],
    targets: [
        .executableTarget(name: "SStatMenu"),
        .testTarget(name: "SStatMenuTests", dependencies: ["SStatMenu"])
    ]
)
