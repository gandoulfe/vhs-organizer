// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "VHSOrganizer",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "VHSOrganizer", path: "Sources/VHSOrganizer")
    ]
)
