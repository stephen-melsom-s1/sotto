// swift-tools-version: 6.2
import PackageDescription

// Separate from SottoKit because the app needs an older SDK than the default; build it with scripts/build-app.sh.
let package = Package(
    name: "Sotto",
    platforms: [.macOS(.v26)],
    dependencies: [.package(path: "../Packages/SottoKit"), .package(path: "../Packages/SottoAI")],
    targets: [
        .executableTarget(
            name: "Sotto",
            dependencies: ["SottoTranscript", "SottoSpeech", "SottoStore", "SottoExport", "SottoCapture"].map {
                .product(name: $0, package: "SottoKit")
            } + [.product(name: "SottoAI", package: "SottoAI")],
            path: "Sources",
            swiftSettings: [.defaultIsolation(MainActor.self)])
    ]
)
