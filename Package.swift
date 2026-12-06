// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "XM5Studio",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "XM5Studio", targets: ["XM5Studio"]),
        .executable(name: "xm5-bench", targets: ["XM5Bench"]),
    ],
    targets: [
        // Pure DSP: filters, real-time processor, analyser. No Core Audio HAL, no UI.
        .target(name: "XM5DSP", path: "Sources/XM5DSP"),
        // Models, presets, persistence, preset → DSP compilation.
        .target(name: "XM5Core", dependencies: ["XM5DSP"], path: "Sources/XM5Core"),
        // Apple Music companion: Music.app scripting, now playing, library, history, genre mapping.
        // Deliberately independent of the DSP / audio engine.
        .target(name: "XM5Music", path: "Sources/XM5Music"),
        // Core Audio HAL: device discovery, process tap, aggregate device, IOProc.
        .target(name: "XM5Audio", dependencies: ["XM5DSP"], path: "Sources/XM5Audio"),
        // Headphone control over Bluetooth (Sony MDR protocol): noise cancelling, ambient sound, battery.
        // Independent of the audio engine; works even when the audio itself runs over the 3.5 mm cable.
        .target(name: "XM5Control", path: "Sources/XM5Control"),
        // SwiftUI application.
        .executableTarget(name: "XM5Studio", dependencies: ["XM5DSP", "XM5Core", "XM5Audio", "XM5Music", "XM5Control"],
                          path: "Sources/XM5Studio"),
        // Offline benchmark: CPU cost of the DSP chain with generated signals.
        .executableTarget(name: "XM5Bench", dependencies: ["XM5DSP", "XM5Core", "XM5Audio"], path: "Sources/XM5Bench"),
        .testTarget(name: "XM5DSPTests", dependencies: ["XM5DSP"], path: "Tests/XM5DSPTests"),
        .testTarget(name: "XM5MusicTests", dependencies: ["XM5Music", "XM5Core"], path: "Tests/XM5MusicTests"),
        .testTarget(name: "XM5ControlTests", dependencies: ["XM5Control"], path: "Tests/XM5ControlTests"),
        .testTarget(name: "XM5CoreTests", dependencies: ["XM5Core", "XM5DSP"], path: "Tests/XM5CoreTests"),
    ]
)
