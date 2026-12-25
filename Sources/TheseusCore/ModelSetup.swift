import CoreML
import Foundation
import Speech
import FluidAudio

/// First-run setup: Apple's on-device speech model for the session's language, and the speaker-label model
/// (FluidAudio's Sortformer, from Hugging Face). Both download once and are cached by the system or the app.
enum ModelSetup {
    private static let speakerKey = "speakerModelReady"

    static var speakerModelReady: Bool { UserDefaults.standard.bool(forKey: speakerKey) }

    static func speechModelInstalled(_ language: SessionLanguage) async -> Bool {
        guard let module = await module(language) else { return false }
        return await AssetInventory.status(forModules: [module]) == .installed
    }

    /// Downloads what's missing. `progress` gets the overall fraction (0...1) and what is downloading.
    static func install(speakers: Bool, language: SessionLanguage, progress: @escaping @Sendable (Double, String) -> Void) async throws {
        guard SpeechTranscriber.isAvailable else {
            throw LLMError(kind: .api, message: "On-device speech transcription isn't available on this device.")
        }
        guard let module = await module(language) else {
            throw LLMError(kind: .api, message: "\(language.name) speech transcription isn't supported on this device.")
        }
        let speechShare = speakers && !speakerModelReady ? 0.6 : 1.0
        progress(0, "the speech model")
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            let watch = request.progress.observe(\.fractionCompleted) { p, _ in
                progress(p.fractionCompleted * speechShare, "the speech model")
            }
            defer { watch.invalidate() }
            try await request.downloadAndInstall()
        }
        if speakers && !speakerModelReady {
            progress(speechShare, "the speaker-label model")
            _ = try await SortformerModels.loadFromHuggingFace(config: .default, computeUnits: .cpuAndNeuralEngine, progressHandler: { d in
                progress(speechShare + (1 - speechShare) * d.fractionCompleted, "the speaker-label model")
            })
            UserDefaults.standard.set(true, forKey: speakerKey)
        }
        progress(1, "")
    }

    private static func module(_ language: SessionLanguage) async -> SpeechTranscriber? {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language.locale) else { return nil }
        return SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
    }
}
