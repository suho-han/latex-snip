// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LaTeXSnip",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "LaTeXSnip", targets: ["LaTeXSnip"]),
    ],
    targets: [
        .executableTarget(name: "LaTeXSnip", path: "Sources/LaTeXSnip"),
        .testTarget(name: "LaTeXSnipTests", dependencies: ["LaTeXSnip"], path: "Tests/LaTeXSnipTests"),
    ],
    swiftLanguageModes: [.v5]
)
