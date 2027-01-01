// swift-tools-version:5.9

import PackageDescription

let deps: [(String, String)] = [
    ("AssistantKit", "../AssistantKit"),
    ("BasicAlerts", "../BasicAlerts"),
    ("SharedCore", "../SharedCore"),
    ("TelegramContext", "../TelegramContext"),
    ("TelegramMediaImages", "../TelegramMediaImages"),
    ("HiddenChatHooks", "../HiddenChatHooks"),
    ("HiddenChats", "../HiddenChats"),
    ("InputDataUI", "../InputDataUI"),
    ("LocalAnimations", "../LocalAnimations"),
    ("SelectPeersUI", "../SelectPeersUI"),
]

let package = Package(
    name: "AssistantUI",
    platforms: [.macOS(.v10_13)],
    products: [
        .library(name: "AssistantUI", targets: ["AssistantUI"]),
    ],
    dependencies: [
        .package(name: "Loom", path: "../Loom"),
        .package(name: "LoomTelegram", path: "../LoomTelegram"),
    ] + deps.map { .package(name: $0.0, path: $0.1) },
    targets: [
        .target(
            name: "AssistantUI",
            dependencies: [
                .product(name: "LoomCore", package: "Loom"),
                .product(name: "LoomTelegram", package: "LoomTelegram"),
            ] + deps.map { .product(name: $0.0, package: $0.0) },
            path: "Sources/AssistantUI",
            exclude: ["Loom"], plugins: [.plugin(name: "LoomScreensPlugin", package: "LoomTelegram")]),
    ]
)
