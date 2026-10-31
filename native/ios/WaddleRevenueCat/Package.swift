// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WaddleRevenueCatBridge",
    platforms: [.iOS(.v15), .macOS(.v12)],
    products: [.library(name: "WaddleRevenueCatBridge", type: .static, targets: ["WaddleRevenueCatBridge"])],
    dependencies: [.package(url: "https://github.com/RevenueCat/purchases-ios.git", exact: "5.95.0")],
    targets: [.target(name: "WaddleRevenueCatBridge",
                      dependencies: [.product(name: "RevenueCat", package: "purchases-ios")])]
)
