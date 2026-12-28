import AVFoundation
import Combine
import SwiftUI
import UIKit
import UserNotifications

/// Card frequency on the phone (Settings): the Mac's levels without Eager, so no reasoning notes. Balanced is stored as "normal",
/// its name before v0.5, so a saved choice carries over.
enum CardFrequency: String, CaseIterable, Identifiable {
    case off, quiet, balanced = "normal"
    var id: String { rawValue }
    var title: String { proactivity.title }
    var proactivity: Proactivity {
        switch self {
        case .off: return .off
        case .quiet: return .quiet
        case .balanced: return .balanced
        }
    }
}

/// The phone app's state: the library, the live session and the microphone.
@MainActor
final class PhoneModel: ObservableObject {
    @Published private(set) var library: [SessionSummary] = []
    /// The chat being listened to; nil on Home.
    @Published private(set) var live: Session?
    @Published private(set) var ending = false
    /// Shown after End: the session folder to open as a recap.
    @Published var recapFor: SessionSummary? { didSet { if recapFor != nil { recapRequests += 1 } } }
    /// Counts those, so a chat that is already on screen is read again from disk.
    private(set) var recapRequests = 0
    /// Something to tell the user about a shared session: over Home, or over the live chat.
    @Published var notice: (title: String, text: String)?
    @Published var liveNotice: (title: String, text: String)?
    @Published var showSettings = false
    @Published var settingsReason: String?
    @Published private(set) var hasKey = false
    /// Debug: which tab session detail opens on (`-openLatest <tab>`).
    var initialTab: String?

    let transcriber = Transcriber()
    private var cancellables: Set<AnyCancellable> = []
    private var liveCancellables: Set<AnyCancellable> = []
    private var replayTask: Task<Void, Never>?
    /// A call, Siri or another app took the mic mid-chat; listening resumes when the system says so, or on Resume.
    @Published private(set) var interrupted = false
    /// Paused with the Pause button: the mic is off and the engine starts nothing until Resume.
    @Published private(set) var paused = false
    /// First-run download of the speech and speaker models: (fraction, what) while running.
    @Published private(set) var setupProgress: (fraction: Double, what: String)?
    @Published private(set) var setupError: String?
    /// The language chosen under Listen for the next new chat; nil is the default in Settings. That chat uses it up.
    @Published var nextLanguage: SessionLanguage?
    /// The languages whose speech model is known to be installed.
    private var modelsReady: Set<String> = []
    private var seenCards: Set<String> = []

    init() {
        Self.configureForTesting()
        Transcriber.prepareAudioSession = { try PhoneAudio.activate() }
        transcriber.onUtterance = { [weak self] text, source, speaker, startedAt in
            self?.live?.addUtterance(text, source: source, speaker: speaker, startedAt: startedAt)
        }
        // The live screen follows whether Theseus is listening, and nothing else of the microphone's.
        transcriber.$state.removeDuplicates().sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: AVAudioSession.didBecomeInactiveNotification)
            .sink { [weak self] _ in self?.audioBecameInactive() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: AVAudioSession.resumptionRecommendationNotification)
            .sink { [weak self] note in
                let context = note.userInfo?[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext
                self?.audioMayResume(recommended: context?.recommendation == .shouldResume)
            }
            .store(in: &cancellables)
        // Back in the app after a call or another app had the mic: try to pick up where it left off.
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                guard let self, self.interrupted, !self.paused else { return }
                self.resumeListening()
            }
            .store(in: &cancellables)
        refreshLibrary()
        refreshKey()
        // The language pickers list the languages the recognizer on this iPhone supports.
        Task { await LanguageChoices.shared.load() }
        // Debug builds: `-replay <file>` starts a chat that plays a transcript in (the Simulator has no speech recognition).
        #if DEBUG
        // `-receive <file>`: open a .theseus file as AirDrop would.
        if let path = Self.argument("-receive"), !path.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.receive(URL(fileURLWithPath: path)) }
        }
        // Screenshot hooks: `-showSettings`, `-openLatest [recap|map|cards|transcript]`.
        if Self.argument("-showSettings") != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showSettings = true }
        }
        if let tab = Self.argument("-openLatest"), let s = library.first {
            initialTab = tab
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.recapFor = s }
        }
        // `-showLive <session folder>`: show a saved session as the live chat, for screenshots that cost nothing.
        if let path = Self.argument("-showLive") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showLive(URL(fileURLWithPath: path)) }
        }
        if let path = Self.argument("-replay") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                // `-continueLatest` plays it into the newest saved chat instead of a new one.
                let into = Self.argument("-continueLatest") == nil ? nil : self?.library.first.map { URL(fileURLWithPath: $0.path) }
                self?.startListening(continuing: into, replayFile: URL(fileURLWithPath: path))
            }
        }
        // On-device tests: `-audioFile <path in Documents>` feeds a recording into the live speech path instead of
        // the mic (`-audioSpeed N`); `-listen` starts listening on launch; `-endAfter <seconds>` ends the chat then.
        if let name = Self.argument("-audioFile"), !name.isEmpty {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let url = name.hasPrefix("/") ? URL(fileURLWithPath: name) : docs.appendingPathComponent(name)
            Transcriber.fileInput = (url, Self.argument("-audioSpeed").flatMap(Double.init) ?? 1)
        }
        if Self.argument("-listen") != nil {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.startListening()
            }
        }
        if let secs = Self.argument("-endAfter").flatMap(Double.init) {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(secs))
                self?.end()
            }
        }
        #endif
    }

    // MARK: Library

    func refreshLibrary() { library = SessionSummary.all(in: Session.root) }

    func refreshKey() {
        if ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]?.isEmpty == false { hasKey = true; return }
        hasKey = !(Keychain.loadKey(account: Keychain.anthropicAccount) ?? "").isEmpty
    }

    func rename(_ s: SessionSummary, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = URL(fileURLWithPath: s.path).appendingPathComponent("meta.json")
        guard !t.isEmpty, var meta = Files.readJSON(url, as: SessionMeta.self) else { return }
        meta.title = t
        Files.writeJSON(meta, to: url)
        if var summary = Files.readJSON(URL(fileURLWithPath: s.path).appendingPathComponent("summary.json"), as: SessionSummary.self) {
            summary.title = t
            Files.writeJSON(summary, to: URL(fileURLWithPath: s.path).appendingPathComponent("summary.json"))
        }
        refreshLibrary()
    }

    func delete(_ s: SessionSummary) {
        try? FileManager.default.removeItem(at: URL(fileURLWithPath: s.path))
        refreshLibrary()
    }

    /// A .theseus file was opened (AirDrop, Files): save it and show its recap, ready to continue.
    func receive(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            // iOS leaves a copy of a received file in Documents/Inbox; the library has it now.
            if url.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: url) }
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        do {
            guard let data = try? Data(contentsOf: url) else { throw SessionFile.Problem.damaged }
            let file = try SessionFile.decode(data)
            if let live, live.meta.id == file.meta.id {
                liveNotice = ("This chat is open now", "End it first, then open the file again.")
                return
            }
            let got = try file.install()
            refreshLibrary()
            guard let summary = SessionSummary.load(dir: got.dir) else { throw SessionFile.Problem.damaged }
            if live != nil {
                liveNotice = ("Chat added", "“\(summary.displayTitle)” is in your list. This chat goes on.")
                return
            }
            showSettings = false
            recapFor = summary
            if got.outcome == .separate {
                notice = ("Saved as a separate chat",
                          "The copy on this iPhone was continued too, so both are kept. This one is “\(summary.displayTitle)”.")
            }
        } catch {
            let problem = (title: "Couldn't open “\(url.lastPathComponent)”", text: error.localizedDescription)
            if live != nil { liveNotice = problem } else { notice = problem }
        }
    }

    // MARK: Listening

    var cardFrequency: CardFrequency {
        CardFrequency(rawValue: UserDefaults.standard.string(forKey: "cardFrequency") ?? "") ?? .balanced
    }

    /// Listen: a new chat, or `continuing` a saved one where it ended (its folder).
    /// Without an API key, Settings opens instead and says why.
    func startListening(continuing dir: URL? = nil, replayFile: URL? = nil) {
        guard live == nil else { return }
        refreshKey()
        guard hasKey else {
            settingsReason = "Add your Claude API key to start. It stays in this phone's Keychain."
            showSettings = true
            return
        }
        // Ask for notifications (cards while the phone is locked) before the chat starts, not in the middle of it.
        if replayFile == nil, !askedForNotifications {
            askedForNotifications = true
            Task {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                startListening(continuing: dir)
            }
            return
        }
        // A new chat is in the language shown under Listen; a continued one keeps its own.
        let language = dir.map { SessionLanguage.saved(Files.readJSON($0.appendingPathComponent("meta.json"), as: SessionMeta.self)?.language) }
            ?? nextLanguage ?? .preferred
        // First chat (in this language): download the speech (and speaker-label) models with progress, before listening.
        if replayFile == nil, !modelsReady.contains(language.id) {
            guard setupProgress == nil else { return }
            Task { await prepareModels(language, continuing: dir) }
            return
        }
        let session: Session
        if let dir {
            guard let saved = Session.open(dir: dir, review: true) else {
                notice = ("Couldn't continue this chat", "Its files couldn't be read.")
                return
            }
            session = saved
            Session.abandonOpen(at: dir, except: saved)   // the recap under the live screen is reopened at the end
        } else {
            session = Session.create(language: language)
            nextLanguage = nil
        }
        transcriber.language = session.language
        session.setProactivity(cardFrequency.proactivity)
        session.lineStartedAt = { [weak self] in self?.transcriber.lineStartedAt }
        live = session
        seenCards = Set(session.cards.map(\.id))
        session.$cards
            .sink { [weak self] cards in self?.cardsChanged(cards) }
            .store(in: &liveCancellables)
        // The live screen's views observe the session themselves; announcing its every change here as well redrew
        // Home and the rest of the app behind the live screen each time.
        UIApplication.shared.isIdleTimerDisabled = true
        if let replayFile, let text = try? String(contentsOf: replayFile, encoding: .utf8) {
            replay(text)
        } else {
            transcriber.resetSpeakers()
            Task { await transcriber.startMic() }
        }
    }

    /// End: stop listening, finish the map (final global pass), save, and open the recap.
    func end() {
        guard let session = live, !ending else { return }
        ending = true
        interrupted = false
        paused = false
        replayTask?.cancel()
        replayTask = nil
        transcriber.stop()
        transcriber.resetSpeakers()   // the speaker model leaves memory now; the next session loads it again
        PhoneAudio.deactivate()
        UIApplication.shared.isIdleTimerDisabled = false
        session.stopStartingWork()
        Task {
            await session.finish()
            liveCancellables = []
            live = nil
            ending = false
            refreshLibrary()
            // An empty chat removed itself on close; otherwise open its recap.
            if !session.lines.isEmpty { recapFor = SessionSummary.load(dir: session.dir) }
            #if DEBUG
            // tools/ios-sim.sh waits for this marker.
            if Self.argument("-endAfterReplay") != nil || Self.argument("-endAfter") != nil {
                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                try? Data().write(to: docs.appendingPathComponent("test/ended"))
            }
            #endif
        }
    }

    var isListening: Bool {
        if paused { return false }
        if replayTask != nil { return true }
        switch transcriber.state {
        case .listening, .starting, .replaying: return true
        default: return false
        }
    }

    func micStatus(at now: Date) -> MicStatus {
        if paused { return .paused }
        if replayTask != nil { return .listening }
        return MicStatus(transcriber, paused: interrupted, at: now)
    }

    var micError: String? {
        if case .error(let e) = transcriber.state { return e }
        return nil
    }

    /// Plays a transcript into the live session at about speaking pace (debug and Simulator testing).
    /// `-replaySpeed N` speeds it up.
    private func replay(_ text: String) {
        let lines = ReplayText.utterances(text)
        let speed = Self.argument("-replaySpeed").flatMap(Double.init) ?? 1
        replayTask = Task { [weak self] in
            for line in lines {
                guard let self, !Task.isCancelled, let s = self.live else { break }
                while self.paused && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
                s.addUtterance(line.text, source: .replay, speaker: line.speaker, forceAsk: line.ask)
                let seconds = max(1.0, Double(line.text.wordCount) / 2.5) / max(speed, 0.25)
                try? await Task.sleep(for: .seconds(seconds))
            }
            if Self.argument("-endAfterReplay") != nil || Self.argument("-endAfter") != nil { self?.end() }
            self?.replayTask = nil
        }
    }

    #if DEBUG
    /// A saved session as the live screen: nothing new is heard, so the engine makes no calls. It stands in for
    /// listening as a replay does (Pause and Resume work); don't End it, which would run the final pass.
    private func showLive(_ dir: URL) {
        guard live == nil, let session = Session.open(dir: dir, review: true) else { return }
        live = session
        seenCards = Set(session.cards.map(\.id))
        replayTask = Task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(60)) } }
        if Self.argument("-showResearching") != nil { session.playbackResearching("Co-op graduates earn more than other graduates") }
    }
    #endif

    private func prepareModels(_ language: SessionLanguage, continuing dir: URL?) async {
        setupError = nil
        let speakers = Transcriber.diarizationEnabled
        if await ModelSetup.speechModelInstalled(language), !speakers || ModelSetup.speakerModelReady {
            modelsReady.insert(language.id)
            startListening(continuing: dir)
            return
        }
        setupProgress = (0, "the speech model")
        do {
            try await ModelSetup.install(speakers: speakers, language: language) { [weak self] fraction, what in
                Task { @MainActor [weak self] in
                    guard let self, self.setupProgress != nil else { return }
                    self.setupProgress = (fraction, what)
                }
            }
            setupProgress = nil
            modelsReady.insert(language.id)
            startListening(continuing: dir)
        } catch {
            setupProgress = nil
            setupError = "Couldn't get the speech models ready: \(error.localizedDescription) Check your connection and tap Listen to try again."
        }
    }

    // iOS 27: the session reports it became inactive (a call or Siri took the mic), then later whether to resume.
    private func audioBecameInactive() {
        guard live != nil, replayTask == nil, isListening else { return }
        transcriber.stop()        // keep the chat; only listening stops
        interrupted = true
    }

    private func audioMayResume(recommended: Bool) {
        guard interrupted, !paused, live != nil else { return }
        if recommended { resumeListening() }   // otherwise wait for the Resume button
    }

    /// Pause: the line being said is kept, then the mic stops and the engine starts nothing (no spend)
    /// until Resume. Questions already asked are still answered.
    func pause() {
        guard let session = live, !ending, !paused else { return }
        paused = true
        session.paused = true
        interrupted = false
        guard replayTask == nil else { return }   // a replay waits between lines instead
        transcriber.flushPending()
        transcriber.stop()
        PhoneAudio.deactivate()
    }

    /// Resume after Pause, an interruption or a microphone error.
    func resumeListening() {
        guard let session = live, !ending else { return }
        let wasPaused = paused
        paused = false
        session.paused = false
        interrupted = false
        if wasPaused && replayTask != nil { return }
        Task { await transcriber.startMic() }
    }

    /// The chat is live but not listening: paused, interrupted, or the mic failed.
    var canResume: Bool { live != nil && !ending && (paused || (!isListening && (interrupted || micError != nil))) }

    // MARK: Asking out loud

    /// Ask held down: everything said until it is let go is the question. A line already in progress is
    /// committed first, as an ordinary line, so it can't become part of the question.
    func beginAsk() {
        guard let session = live, !ending else { return }
        session.beginAsk(flush: transcriber.flushPending)
    }

    /// Ask let go: send what was said while held, then go back to listening as usual. Returns whether a
    /// question was sent (false when nothing was heard).
    func endAsk() async -> Bool {
        guard let session = live else { return false }
        return await session.endAsk(flush: transcriber.flushPending)
    }

    // MARK: Cards: a light haptic on arrival, a notification when the phone is locked

    private func cardsChanged(_ cards: [Card]) {
        let new = cards.filter { !seenCards.contains($0.id) }
        guard !new.isEmpty else { return }
        new.forEach { seenCards.insert($0.id) }
        if UIApplication.shared.applicationState == .active {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } else {
            let l = live?.language ?? .english   // the card's own words are in the chat's language, so the note about it is too
            for c in new {
                let content = UNMutableNotificationContent()
                content.title = c.confidence == .low && c.unsearched != true ? l.text(.unverifiedCard, l.shown(c.headline)) : l.shown(c.headline)
                content.body = l.shown(c.detail)
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: c.id, content: content, trigger: nil))
            }
        }
    }

    private var askedForNotifications: Bool {
        get { UserDefaults.standard.bool(forKey: "askedForNotifications") }
        set { UserDefaults.standard.set(newValue, forKey: "askedForNotifications") }
    }

    // MARK: Testing hooks

    static func argument(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: name) else { return nil }
        return i + 1 < args.count ? args[i + 1] : ""
    }

    /// `-library <folder>` points the app at another session folder (screenshots, tests).
    private static func configureForTesting() {
        #if DEBUG
        if let lib = argument("-library"), !lib.isEmpty {
            Session.libraryOverride = URL(fileURLWithPath: lib)
        }
        #endif
        try? FileManager.default.createDirectory(at: Session.root, withIntermediateDirectories: true)
    }
}

/// The phone's audio session: record with Bluetooth and AirPods allowed; keeps running when the screen locks
/// (UIBackgroundModes: audio).
enum PhoneAudio {
    static func activate() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP, .defaultToSpeaker, .mixWithOthers])
        try s.setActive(true)
        // Listen with the phone's own mic even when AirPods are connected: a headset mic hears only its wearer
        // (and Bluetooth's call mode lowers audio quality). Output can still go to the headset.
        if let builtIn = s.availableInputs?.first(where: { $0.portType == .builtInMic }) {
            try? s.setPreferredInput(builtIn)
        }
        #if DEBUG
        NSLog("[Theseus] audio route in=%@ out=%@ rate=%.0f inputGain=%.2f",
              s.currentRoute.inputs.map { "\($0.portType.rawValue):\($0.portName)" }.joined(separator: ","),
              s.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ","),
              s.sampleRate, s.inputGain)
        #endif
    }

    /// The input iOS is using now, for the live screen ("iPhone Microphone", "AirPods Pro").
    static var inputName: String? { AVAudioSession.sharedInstance().currentRoute.inputs.first?.portName }

    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
