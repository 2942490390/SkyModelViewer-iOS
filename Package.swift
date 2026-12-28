// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "ViewerCore", platforms: [.macOS(.v13), .iOS(.v16)],
    products: [.library(name: "ViewerCore", targets: ["ViewerCore"])],
    dependencies: [.package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.19")],
    targets: [
        .target(name: "ViewerCore", dependencies: [.product(name: "ZIPFoundation", package: "ZIPFoundation")]),
        .testTarget(name: "ViewerCoreTests", dependencies: ["ViewerCore", .product(name: "ZIPFoundation", package: "ZIPFoundation")])
    ])
