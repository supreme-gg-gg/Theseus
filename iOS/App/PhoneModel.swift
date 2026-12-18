import AVFoundation
import Combine
import SwiftUI
import UIKit
import UserNotifications

/// Card frequency on the phone (Settings). Normal is the Mac's Balanced pacing.
enum CardFrequency: String, CaseIterable, Identifiable {
    case off, quiet, normal
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var proactivity: Proactivity {
        switch self {
        case .off: return .off
        case .quiet: return .quiet
        case .normal: return .balanced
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
    @Published var recapFor: SessionSummary?
    @Published var showSettings = false
    @Published var settingsReason: String?
    @Published private(set) var hasKey = false
    /// Debug: which tab session detail opens on (`-openLatest <tab>`).
    var initialTab: String?

    let transcriber = Transcriber()
    private var cancellables: Set<AnyCancellable> = []
    private var liveCancellables: Set<AnyCancellable> = []
    private var replayTask: Task<Void, Never>?
    private var wasListeningBeforeInterruption = false
    private var seenCards: Set<String> = []

    init() {
        Self.configureForTesting()
        Transcriber.prepareAudioSession = { try PhoneAudio.activate() }
        transcriber.onUtterance = { [weak self] text, source, speaker in
            self?.live?.addUtterance(text, source: source, speaker: speaker)
        }
        transcriber.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .sink { [weak self] note in self?.handleInterruption(note) }
            .store(in: &cancellables)
        refreshLibrary()
        refreshKey()
        // Debug builds: `-replay <file>` starts a chat that plays a transcript in (the Simulator has no speech recognition).
        #if DEBUG
        // Screenshot hooks: `-showSettings`, `-openLatest [recap|map|cards|transcript]`.
        if Self.argument("-showSettings") != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.showSettings = true }
        }
        if let tab = Self.argument("-openLatest"), let s = library.first {
            initialTab = tab
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.recapFor = s }
        }
        if let path = Self.argument("-replay") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.startListening(replayFile: URL(fileURLWithPath: path))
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

    // MARK: Listening

    var cardFrequency: CardFrequency {
        CardFrequency(rawValue: UserDefaults.standard.string(forKey: "cardFrequency") ?? "") ?? .normal
    }

    /// Listen: a new chat. Without an API key, Settings opens instead and says why.
    func startListening(replayFile: URL? = nil) {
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
                startListening()
            }
            return
        }
        let session = Session.create()
        session.setProactivity(cardFrequency.proactivity)
        live = session
        seenCards = []
        session.$cards
            .sink { [weak self] cards in self?.cardsChanged(cards) }
            .store(in: &liveCancellables)
        session.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &liveCancellables)
        UIApplication.shared.isIdleTimerDisabled = true
        if let replayFile, let text = try? String(contentsOf: replayFile, encoding: .utf8) {
            replay(text)
        } else {
            Task { await transcriber.startMic() }
        }
    }

    /// End: stop listening, finish the map (final global pass), save, and open the recap.
    func end() {
        guard let session = live, !ending else { return }
        ending = true
        replayTask?.cancel()
        replayTask = nil
        transcriber.stop()
        PhoneAudio.deactivate()
        UIApplication.shared.isIdleTimerDisabled = false
        Task {
            while session.isBusy { try? await Task.sleep(for: .milliseconds(200)) }
            await session.finishMap()
            session.close()
            liveCancellables = []
            let summary = SessionSummary.load(dir: session.dir)
            live = nil
            ending = false
            refreshLibrary()
            if !session.lines.isEmpty { recapFor = summary }
            else { try? FileManager.default.removeItem(at: session.dir); refreshLibrary() }
            #if DEBUG
            // tools/ios-sim.sh waits for this marker.
            if Self.argument("-endAfterReplay") != nil {
                let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                try? Data().write(to: docs.appendingPathComponent("test/ended"))
            }
            #endif
        }
    }

    var isListening: Bool {
        if replayTask != nil { return true }
        switch transcriber.state {
        case .listening, .starting, .replaying: return true
        default: return false
        }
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
                s.addUtterance(line.text, source: .replay, speaker: line.speaker)
                let seconds = max(1.0, Double(line.text.wordCount) / 2.5) / max(speed, 0.25)
                try? await Task.sleep(for: .seconds(seconds))
            }
            if Self.argument("-endAfterReplay") != nil { self?.end() }
            self?.replayTask = nil
        }
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            // A call or Siri took the mic: keep the chat, stop listening until it ends.
            wasListeningBeforeInterruption = live != nil && replayTask == nil && isListening
            if wasListeningBeforeInterruption { transcriber.stop() }
        case .ended:
            if wasListeningBeforeInterruption, live != nil { Task { await transcriber.startMic() } }
            wasListeningBeforeInterruption = false
        @unknown default: break
        }
    }

    // MARK: Cards: a light haptic on arrival, a notification when the phone is locked

    private func cardsChanged(_ cards: [Card]) {
        let new = cards.filter { !seenCards.contains($0.id) }
        guard !new.isEmpty else { return }
        new.forEach { seenCards.insert($0.id) }
        if UIApplication.shared.applicationState == .active {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } else {
            for c in new {
                let content = UNMutableNotificationContent()
                content.title = c.headline
                content.body = c.detail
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
        if let lib = argument("-library"), !lib.isEmpty {
            Session.libraryOverride = URL(fileURLWithPath: lib)
        }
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
    }

    static func deactivate() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
