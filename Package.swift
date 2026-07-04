// swift-tools-version:5.9
import PackageDescription

// Alakazam iOS SDK — a thin, dependency-free client for the Alakazam programmable-worlds
// REST API (https://api.alakazam.gg/v1). Mirrors the shipped Unity + Unreal SDKs 1:1.
// Foundation + AVFoundation only — no external packages.
let package = Package(
    name: "AlakazamPortal",
    platforms: [
        .iOS(.v15),
        .macOS(.v12)
    ],
    products: [
        .library(name: "AlakazamPortal", targets: ["AlakazamPortal"])
    ],
    targets: [
        .target(name: "AlakazamPortal")
    ]
)
