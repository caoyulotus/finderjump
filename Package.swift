// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FinderJump",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "FinderJump",
            path: "Sources/FinderJump"
        )
    ]
)
