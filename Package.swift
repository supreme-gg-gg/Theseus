// swift-tools-version:5.9
// Theseus MVP: live on-device transcription -> Claude or Gemini -> evidence-backed
// research cards and a live argument map, in a native SwiftUI Mac app.
import PackageDescription

let package = Package(
    name: "Theseus",
    platforms: [.macOS("27.0")],
    targets: [
        .executableTarget(name: "Theseus", path: "Sources/Theseus")
    ]
)
