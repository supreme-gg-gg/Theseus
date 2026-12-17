// swift-tools-version:5.9
// Theseus: live on-device transcription -> Claude -> evidence-backed research cards and a live
// argument map, in a native SwiftUI Mac app. FluidAudio provides on-device speaker diarization.
import PackageDescription

let package = Package(
    name: "Theseus",
    platforms: [.macOS("27.0")],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.7")
    ],
    targets: [
        .executableTarget(name: "Theseus",
                          dependencies: [.product(name: "FluidAudio", package: "FluidAudio")],
                          path: "Sources/Theseus")
    ]
)
