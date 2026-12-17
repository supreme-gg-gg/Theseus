import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@main
enum Entry {
    static func main() {
        if CLI.runIfRequested() { return }
        TheseusApp.main()
    }
}

struct TheseusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var app = AppModel()

    var body: some Scene {
        WindowGroup("Theseus") {
            RootView()
                .environmentObject(app)
                .frame(minWidth: 1150, minHeight: 700)
        }
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(after: .newItem) {
                Button("New Session") { app.newSession() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Menu("Open Recent Session") {
                    ForEach(Session.list().prefix(15)) { m in
                        Button(m.title) { app.open(m.id) }
                    }
                }
            }
            CommandMenu("Session") {
                Button("Start / Pause Listening") { app.toggleListening() }
                    .keyboardShortcut("l", modifiers: [.command])
                Button("Ask Theseus…") { app.focusAskRequest += 1 }
                    .keyboardShortcut("k", modifiers: [.command])
                Button("Listen for a Question (⌃⌥Space)") { app.hotkeyPressed() }
            }
            // DEV ONLY: remove this menu for production (see README, "Developer-only UI").
            CommandMenu("Developer") {
                Button("Open Run Folder…") { app.pickRunFolder() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Replay Transcript File…") { app.pickTranscriptForReplay() }
                Button("Replay Audio File…") { app.pickAudioForReplay() }
                Picker("Replay Speed", selection: $app.replaySpeed) {
                    Text("1×").tag(1.0); Text("2×").tag(2.0); Text("4×").tag(4.0); Text("8×").tag(8.0)
                }
                Button("Stop Replay") { app.stopReplay() }
                Divider()
                Button("Show Estimated Cost") {
                    let a = NSAlert()
                    a.messageText = String(format: "Estimated cost so far: $%.2f", app.session.estimatedCost)
                    a.runModal()
                }
                Button("Reveal Session Folder in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.session.dir]) }
            }
        }
        Settings { SettingsView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare SwiftPM executable rather than a bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// App-wide state: the open session, the transcriber, the hotkey and replay.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var session: Session
    let transcriber = Transcriber()
    @Published var focusAskRequest = 0
    @Published private(set) var replayingTranscript = false
    @Published var replaySpeed: Double = 2

    private var hotKey: GlobalHotKey?
    private var replayTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init() {
        // `--open <folder>` (e.g. open build/Theseus.app --args --open runs/x) shows a past run.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--open"), i + 1 < args.count,
           let s = Session.open(dir: URL(fileURLWithPath: args[i + 1]).standardizedFileURL, review: true) {
            session = s
        } else {
            session = Session.list().first.flatMap { Session.open(id: $0.id) } ?? Session.create()
        }
        transcriber.onUtterance = { [weak self] text, source in
            self?.session.addUtterance(text, source: source)
        }
        hotKey = GlobalHotKey { [weak self] in
            MainActor.assumeIsolated { self?.hotkeyPressed() }
        }
        // Re-publish transcriber changes so menu titles etc. stay current.
        transcriber.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
    }

    var isListening: Bool {
        switch transcriber.state {
        case .listening, .starting, .replaying: return true
        default: return false
        }
    }

    // MARK: Sessions

    func newSession() {
        stopReplay()
        session.close()
        session = Session.create()
    }

    func open(_ id: String) {
        guard id != session.meta.id, let s = Session.open(id: id) else { return }
        stopReplay()
        session.close()
        session = s
    }

    /// Show a past session or command-line run (a folder with meta.json, transcript.jsonl, cards.json, map.json).
    func pickRunFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose a run folder (for example runs/<name> from `Theseus replay`)."
        let runs = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("runs")
        if FileManager.default.fileExists(atPath: runs.path) { panel.directoryURL = runs }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let s = Session.open(dir: url, review: true) else {
            let alert = NSAlert()
            alert.messageText = "That folder isn't a Theseus run"
            alert.informativeText = "Pick a folder that contains meta.json, such as runs/<name> from a command-line replay."
            alert.runModal()
            return
        }
        stopReplay()
        transcriber.stop()
        session.close()
        session = s
    }

    // MARK: Listening

    func toggleListening() {
        if isListening { transcriber.stop() } else { Task { await transcriber.startMic() } }
    }

    /// ⌃⌥Space: the next thing said is a question for Theseus. Starts the mic if needed.
    func hotkeyPressed() {
        if !isListening { Task { await transcriber.startMic() } }
        session.armQuestion()
        NSSound(named: "Tink")?.play()
    }

    // MARK: Replay (test the pipeline on past material without talking)

    func pickTranscriptForReplay() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, UTType(filenameExtension: "md") ?? .plainText]
        panel.message = "Choose a transcript (.txt or .md). Each non-empty line is replayed as one utterance."
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        replayTranscript(text)
    }

    func replayTranscript(_ text: String) {
        stopReplay()
        transcriber.stop()
        let lines = text.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        replayingTranscript = true
        replayTask = Task { [weak self] in
            for line in lines {
                guard let self, !Task.isCancelled else { break }
                self.session.addUtterance(line, source: .replay)
                // Pace like real speech (~150 words per minute), sped up by replaySpeed.
                let seconds = max(1.0, Double(line.wordCount) / 2.5) / max(self.replaySpeed, 0.25)
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            }
            self?.replayingTranscript = false
        }
    }

    func pickAudioForReplay() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.message = "Choose a recording. It is transcribed on this Mac first, then replayed at the replay speed."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        stopReplay()
        Task { await transcriber.replayAudio(url: url, speed: replaySpeed) }
    }

    func stopReplay() {
        replayTask?.cancel()
        replayTask = nil
        replayingTranscript = false
        if transcriber.state == .replaying { transcriber.stop() }
    }
}
