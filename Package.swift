// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LitePaste",
    platforms: [.macOS(.v14)],
    products: [.library(name: "R1Core", targets: ["R1Core"])],
    targets: [
        .target(name: "R1Core"),
        .testTarget(name: "R1CoreTests", dependencies: ["R1Core"])
    ]
)
