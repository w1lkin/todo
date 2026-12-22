// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Todo",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Todo", targets: ["Todo"])
    ],
    targets: [
        .executableTarget(name: "Todo", path: "Sources/Todo"),
        .testTarget(name: "TodoTests", dependencies: ["Todo"], path: "Tests/TodoTests")
    ],
    swiftLanguageModes: [.v5]
)
