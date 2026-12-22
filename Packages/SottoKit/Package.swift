// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SottoKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SottoTranscript", targets: ["SottoTranscript"]),
        .library(name: "SottoSpeech", targets: ["SottoSpeech"]),
        .library(name: "SottoStore", targets: ["SottoStore"]),
        .library(name: "SottoExport", targets: ["SottoExport"]),
        .library(name: "SottoCapture", targets: ["SottoCapture"]),
        .executable(name: "sotto-cli", targets: ["sotto-cli"]),
    ],
    dependencies: [
        // Pre-1.0: minor versions may break the API. Traits leave out text-to-speech and its resources.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", .upToNextMinor(from: "0.18.8"), traits: ["Diarizer"]),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.0"),
    ],
    targets: [
        // Plain transcript types and logic, without the speech models.
        .target(name: "SottoTranscript"),
        .target(name: "SottoSpeech", dependencies: ["SottoTranscript", .product(name: "FluidAudio", package: "FluidAudio")]),
        .target(name: "SottoStore", dependencies: ["SottoTranscript", .product(name: "GRDB", package: "GRDB.swift")]),
        .target(name: "SottoExport", dependencies: ["SottoTranscript"]),
        .target(name: "SottoCapture"),
        .executableTarget(name: "sotto-cli", dependencies: ["SottoSpeech"]),
        .testTarget(name: "SottoTranscriptTests", dependencies: ["SottoTranscript"]),
        .testTarget(name: "SottoSpeechTests", dependencies: ["SottoSpeech"]),
        .testTarget(name: "SottoCaptureTests", dependencies: ["SottoCapture"]),
        .testTarget(name: "SottoStoreTests", dependencies: ["SottoStore"]),
        .testTarget(name: "SottoExportTests", dependencies: ["SottoExport"]),
    ]
)
