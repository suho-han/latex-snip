// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LaTeXSnip",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "LaTeXSnip", targets: ["LaTeXSnip"]),
    ],
    targets: [
        // Headers of ONNX Runtime plus a small shim that opens the library at run
        // time. Nothing is linked: the library is downloaded with the model.
        .target(name: "COnnxRuntime", path: "Sources/COnnxRuntime", exclude: ["vendor/LICENSE"]),
        .executableTarget(name: "LaTeXSnip", dependencies: ["COnnxRuntime"], path: "Sources/LaTeXSnip"),
        .testTarget(name: "LaTeXSnipTests", dependencies: ["LaTeXSnip"], path: "Tests/LaTeXSnipTests"),
    ],
    swiftLanguageModes: [.v5]
)
