// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "Murmur",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Murmur", targets: ["Murmur"]),
        .executable(name: "MurmurEngine", targets: ["MurmurEngine"]),
    ],
    dependencies: [
        .package(url: "https://github.com/soffes/HotKey.git", from: "0.2.1"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
    ],
    targets: [
        // ONNX Runtime 1.24.2, the unmodified archive from Microsoft's release
        // (MIT licence inside). The official Swift package that used to deliver
        // it is no longer on GitHub, and its download host has a broken
        // certificate, so a copy sits on this repository's release
        // `deps-onnxruntime-1.24.2`. The checksum is the one Microsoft's
        // package pinned.
        .binaryTarget(
            name: "onnxruntime",
            url: "https://github.com/ronicayu/murmur/releases/download/deps-onnxruntime-1.24.2/pod-archive-onnxruntime-c-1.24.2.zip",
            checksum: "f7100a992d2a8135168c8afd831e6a58b465349101982aa58b3e11d36e600b54"
        ),
        .binaryTarget(
            name: "SherpaOnnxC",
            path: "vendor/sherpa-onnx.xcframework"
        ),
        .executableTarget(
            name: "Murmur",
            dependencies: [
                "HotKey",
                // No Swift code imports this. The vendored sherpa-onnx static
                // library needs the ONNX Runtime symbols at link time.
                "onnxruntime",
                "SherpaOnnxC",
                "Sparkle",
            ],
            path: ".",
            exclude: ["Package.swift", "Scripts", "Tests", "EngineHelper"],
            resources: [.copy("Resources")],
            linkerSettings: [
                .linkedLibrary("c++"),
                // Scripts/build-release.sh copies Sparkle.framework into
                // Contents/Frameworks, which is where the app looks for it.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        // The speech engine as a process of its own, so that the gigabytes it
        // holds go back to the system when the app ends that process. Its
        // sources are symbolic links to the app's own engine files: one copy
        // of the code, compiled into both.
        .executableTarget(
            name: "MurmurEngine",
            dependencies: [
                "onnxruntime",
                "SherpaOnnxC",
            ],
            path: "EngineHelper",
            linkerSettings: [
                .linkedLibrary("c++"),
            ]
        ),
        .testTarget(
            name: "MurmurTests",
            dependencies: ["Murmur"],
            path: "Tests"
        ),
    ]
)
