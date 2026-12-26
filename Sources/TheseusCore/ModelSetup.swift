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
        await makeRoom(for: module)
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

    /// The system lets an app keep the speech models of a few languages at a time (five on macOS 27), and Theseus
    /// offers seven. Asking for one more fails with "Too many allocated locales", so before a new language's model is asked for, the others are
    /// given back until there is room: never the one about to be used, and English last. A model that was given back
    /// stays on the device until the system needs the space, and downloads again if it is gone.
    static func makeRoom(for module: SpeechTranscriber) async {
        let wanted = module.selectedLocales.map { $0.identifier(.bcp47) }
        let held = await AssetInventory.reservedLocales
        guard !held.contains(where: { wanted.contains($0.identifier(.bcp47)) }) else { return }
        var spare = held.filter { $0.language.languageCode != .english } + held.filter { $0.language.languageCode == .english }
        while spare.count >= AssetInventory.maximumReservedLocales, !spare.isEmpty {
            await AssetInventory.release(reservedLocale: spare.removeFirst())
        }
    }

    /// The languages whose speech models the system is keeping for this app, and how many it allows.
    static func keptModels() async -> (locales: [String], limit: Int) {
        (await AssetInventory.reservedLocales.map { $0.identifier(.bcp47) }.sorted(), AssetInventory.maximumReservedLocales)
    }

    /// The languages to offer on this device: of `SessionLanguage.tested`, those Apple's recognizer here has a locale
    /// for. The Mac and the iPhone can differ. Where there is no recognizer at all (the Simulator) it is every
    /// language, so the screens can still be tried with a replayed transcript.
    static func supportedLanguages() async -> [SessionLanguage] {
        let locales = Set(await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) })
        guard SpeechTranscriber.isAvailable, !locales.isEmpty else { return SessionLanguage.tested }
        return SessionLanguage.tested.filter { locales.contains($0.recognizer) }
    }

    private static func module(_ language: SessionLanguage) async -> SpeechTranscriber? {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language.locale) else { return nil }
        return SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [])
    }
}

/// The languages the pickers list. English alone until the recognizer has been asked what it supports, which the
/// apps do as they start.
@MainActor
final class LanguageChoices: ObservableObject {
    static let shared = LanguageChoices()
    @Published private(set) var offered: [SessionLanguage] = [.english]
    private var loaded = false

    func load() async {
        guard !loaded else { return }
        loaded = true
        offered = await ModelSetup.supportedLanguages()
    }

    /// What a picker lists: the languages offered here, and the one in use even if this device can't hear it (a
    /// session that came from another device).
    func list(with current: SessionLanguage) -> [SessionLanguage] {
        offered.contains(current) ? offered : offered + [current]
    }
}
