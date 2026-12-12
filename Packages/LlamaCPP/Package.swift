// swift-tools-version: 5.9
import PackageDescription

// llama.cpp 官方预编译 XCFramework（b5046），含 iOS device + simulator + Metal/Accelerate。
// checksum 经官方文档核实：c19be78b5f00d8d29a25da41042cb7afa094cbf6280a225abe614b03b20029ab
let package = Package(
    name: "LlamaCPP",
    products: [
        .library(name: "LlamaCPP", targets: ["LlamaCPP"])
    ],
    targets: [
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b5046/llama-b5046-xcframework.zip",
            checksum: "c19be78b5f00d8d29a25da41042cb7afa094cbf6280a225abe614b03b20029ab"
        ),
        .target(
            name: "LlamaCPP",
            dependencies: ["llama"]
        )
    ]
)
