// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SottoAI",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SottoAI", targets: ["SottoAI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/awslabs/aws-sdk-swift.git", from: "1.8.53"),
        // Only to import modules the SDK exposes in its API. The SDK pins the exact version, so the range stays open.
        .package(url: "https://github.com/smithy-lang/smithy-swift", "0.278.0"..<"1.0.0"),
    ],
    targets: [
        .target(name: "SottoAI", dependencies: [
            .product(name: "AWSBedrockRuntime", package: "aws-sdk-swift"),
            .product(name: "AWSSDKIdentity", package: "aws-sdk-swift"),
            .product(name: "ClientRuntime", package: "smithy-swift"),
            .product(name: "SmithyHTTPAPI", package: "smithy-swift"),
            .product(name: "SmithyIdentity", package: "smithy-swift"),
        ]),
        .testTarget(name: "SottoAITests", dependencies: [
            "SottoAI",
            .product(name: "SmithyStreams", package: "smithy-swift"),
        ]),
    ]
)
