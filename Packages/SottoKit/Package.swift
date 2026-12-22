// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SottoKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SottoSpeech", targets: ["SottoSpeech"]),
        .executable(name: "sotto-cli", targets: ["sotto-cli"]),
    ],
    dependencies: [
        // Pre-1.0: minor versions may break the API. Traits leave out text-to-speech and its resources.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", .upToNextMinor(from: "0.18.8"), traits: ["Diarizer"]),
    ],
    targets: [
        .target(name: "SottoSpeech", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]),
        .executableTarget(name: "sotto-cli", dependencies: ["SottoSpeech"]),
        .testTarget(name: "SottoSpeechTests", dependencies: ["SottoSpeech"]),
    ]
)
