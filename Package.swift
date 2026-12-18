// swift-tools-version:5.9
// Theseus: live on-device transcription -> Claude -> evidence-backed research cards and a live
// argument map, in native SwiftUI Mac and iPhone apps (the iPhone project is iOS/Theseus.xcodeproj). FluidAudio provides on-device speaker diarization.
import PackageDescription

let package = Package(
    name: "Theseus",
    platforms: [.macOS("27.0"), .iOS("27.0")],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.18.7")
    ],
    targets: [
        // The Mac app and CLI. Sources/TheseusCore (engine, storage, speech, no UI) and Sources/SharedUI are shared with the
        // iPhone app (iOS/Theseus.xcodeproj), which compiles the same files into its own target.
        .executableTarget(name: "Theseus",
                          dependencies: [.product(name: "FluidAudio", package: "FluidAudio")],
                          path: "Sources",
                          sources: ["Theseus", "TheseusCore", "SharedUI"]),
        // Free, offline unit tests of the engine's rules (`make test`): no model calls, no audio.
        .testTarget(name: "TheseusTests", dependencies: ["Theseus"], path: "Tests/TheseusTests"),
    ]
)
