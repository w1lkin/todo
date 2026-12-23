// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "TodoMac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Todo", targets: ["Todo"])
    ],
    dependencies: [
        .package(path: "../TodoCore")
    ],
    targets: [
        .executableTarget(
            name: "Todo",
            dependencies: [
                .product(name: "TodoCore", package: "TodoCore")
            ],
            path: "Sources/Todo"
        ),
        .testTarget(
            name: "TodoTests",
            dependencies: [
                "Todo",
                .product(name: "TodoCore", package: "TodoCore")
            ],
            path: "Tests/TodoTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
