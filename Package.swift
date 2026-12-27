// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LanTransfer",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "LanTransfer", path: "Sources/LanTransfer")
    ]
)
