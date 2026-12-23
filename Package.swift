// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "NotchSwipe",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "NotchSwipe", targets: ["NotchSwipe"])
    ],
    targets: [
        .target(
            name: "NotchSwipeCore",
            path: "Sources/NotchSwipeCore"
        ),
        .executableTarget(
            name: "NotchSwipe",
            dependencies: ["NotchSwipeCore"],
            path: "Sources/NotchSwipe"
        ),
        .testTarget(
            name: "NotchSwipeTests",
            dependencies: ["NotchSwipeCore"],
            path: "Tests/NotchSwipeTests"
        )
    ]
)
