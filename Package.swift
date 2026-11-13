// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ClaudeDog",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "ClaudeDog", targets: ["ClaudeDog"])
    ],
    targets: [
        .executableTarget(
            name: "ClaudeDog",
            path: "Sources/ClaudeDog",
            resources: [
                .process("Resources")
            ]
        )
    ]
)
