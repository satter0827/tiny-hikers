// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TinyHikers",
    defaultLocalization: "en",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "HikersCore", targets: ["HikersCore"]),
        .library(name: "HikersRendering", targets: ["HikersRendering"]),
        .library(name: "HikersUI", targets: ["HikersUI"]),
        .executable(name: "TinyHikersPreview", targets: ["TinyHikersPreview"]),
    ],
    targets: [
        .target(name: "HikersCore"),
        .target(name: "HikersRendering", dependencies: ["HikersCore"], resources: [.process("Resources")]),
        .target(name: "HikersMedia", dependencies: ["HikersRendering", "HikersCore"]),
        .target(
            name: "HikersUI", dependencies: ["HikersMedia", "HikersRendering", "HikersCore"],
            resources: [.process("Resources")]),
        .executableTarget(
            name: "TinyHikersPreview",
            dependencies: ["HikersUI", "HikersMedia", "HikersCore", "HikersRendering"],
            path: "Tools/Preview"),
        .testTarget(
            name: "HikersTests", dependencies: ["HikersCore", "HikersRendering", "HikersUI", "HikersMedia"]),
    ]
)
