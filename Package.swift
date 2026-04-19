// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "fairyisland",
    platforms: [.macOS(.v14)],
    products: [
        .executable(
            name: "fairyisland",
            targets: ["FairyIsland"]
        ),
        .executable(
            name: "fairyisland-bridge",
            targets: ["fairyisland-bridge"]
        ),
    ],
    targets: [
        .target(
            name: "FairyIslandCore",
            path: "Sources/FairyIslandCore"
        ),
        .executableTarget(
            name: "FairyIsland",
            dependencies: ["FairyIslandCore"],
            path: "Sources/FairyIsland",
            resources: [
                .copy("Resources")
            ]
        ),
        .executableTarget(
            name: "fairyisland-bridge",
            dependencies: ["FairyIslandCore"],
            path: "Sources/FairyIslandBridge"
        ),
        .testTarget(
            name: "FairyIslandCoreTests",
            dependencies: ["FairyIslandCore"],
            path: "Tests/FairyIslandCoreTests"
        ),
        .testTarget(
            name: "FairyIslandTests",
            dependencies: ["FairyIsland"],
            path: "Tests/FairyIslandTests"
        ),
    ]
)
