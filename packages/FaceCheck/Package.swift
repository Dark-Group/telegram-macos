// swift-tools-version:5.9

import PackageDescription

let package = Package(
    name: "FaceCheck",
    platforms: [.macOS(.v10_13)],
    products: [
        .library(name: "FaceCheck", targets: ["FaceCheck"]),
    ],
    targets: [
        .target(name: "FaceCheck", path: "Sources/FaceCheck"),
        .executableTarget(name: "FaceLab", dependencies: ["FaceCheck"], path: "Sources/FaceLab"),
        .testTarget(name: "FaceCheckTests", dependencies: ["FaceCheck"], path: "Tests/FaceCheckTests"),
    ]
)
