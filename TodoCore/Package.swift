// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "TodoCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "TodoCore", targets: ["TodoCore"])
    ],
    targets: [
        .target(
            name: "TodoCore",
            path: "Sources/TodoCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .testTarget(
            name: "TodoCoreTests",
            dependencies: ["TodoCore"],
            path: "Tests/TodoCoreTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
