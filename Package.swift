// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "CloverVectorizer",
    platforms: [.macOS(.v12)],
    targets: [
        .executableTarget(name: "CloverVectorizer", path: "Sources/CloverVectorizer")
    ]
)
