import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@main
enum Entry {
    static func main() {
        if CLI.runIfRequested() { return }
        TestLaunch.prepare()
        TheseusApp.main()
    }
}

struct TheseusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var app = AppModel()
    @AppStorage("showTranscript") private var showTranscript = false
    @AppStorage("showDeveloper") private var showDeveloper = false
    @AppStorage(PodcastMode.key) private var podcastMode = false

    var body: some Scene {
        WindowGroup("Theseus") {
            RootView()
                .environmentObject(app)
                .frame(minWidth: 1150, minHeight: 700)
                // A .theseus file (AirDrop, Finder) opens in this window, not in a new one.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .onOpenURL { app.receive($0) }
                .alert(app.notice?.title ?? "", isPresented: Binding(get: { app.notice != nil }, set: { if !$0 { app.notice = nil } })) {
                    Button("OK") { app.notice = nil }
                } message: { Text(app.notice?.text ?? "") }
        }
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About \(BuildInfo.appName)") { BuildInfo.showAbout() }
            }
            CommandGroup(after: .newItem) {
                Button("New Session") { app.newSession() }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Import Recordings…") { app.pickRecordings() }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                Button("Show Imports") { app.showsImports = true }
                    .disabled(app.imports.items.isEmpty)
                Button("New Project…") { app.projectSheet = .edit(nil) }
                Menu("Open Recent Session") {
                    ForEach(app.library.prefix(15)) { s in
                        Button(s.displayTitle) { app.open(s) }
                    }
                }
            }
            CommandGroup(before: .sidebar) {
                Button("Back to Project") { app.backToProject() }
                    .keyboardShortcut("[", modifiers: [.command])
                    .disabled(app.projectToGoBackTo == nil)
                Divider()
                Button(showTranscript ? "Hide Transcript" : "Show Transcript") { showTranscript.toggle() }
                    .keyboardShortcut("t", modifiers: [.command, .control])
                Divider()
                Button("Zoom In") { app.mapZoom.send(.in) }.keyboardShortcut("+", modifiers: [.command])
                Button("Zoom Out") { app.mapZoom.send(.out) }.keyboardShortcut("-", modifiers: [.command])
                Button("Zoom to Fit") { app.mapZoom.send(.fit) }.keyboardShortcut("0", modifiers: [.command])
                Divider()
            }
            CommandMenu("Session") {
                // Both are about the session on screen, so not while a project's page is there instead.
                Button("Recap") { app.showRecapRequest += 1 }
                    .keyboardShortcut("r", modifiers: [.command])
                    .disabled(app.shownProject != nil)
                Button("Outline…") { app.showOutlineRequest += 1 }
                    .keyboardShortcut("o", modifiers: [.command, .option])
                    .disabled(app.shownProject != nil)
                if app.shownProject == nil, !app.session.lines.isEmpty { AddToProjectMenu(summary: app.session.summary).environmentObject(app) }
                Divider()
                Button(app.listenCommand) { app.toggleListening() }
                    .keyboardShortcut("l", modifiers: [.command])
                    .disabled(app.importOnScreen)
                Button("End Session") { app.end() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(!app.canEnd)
                Button(app.needsEndToShare ? "End and Share…" : "Share Session…") { app.shareOpenSession() }
                    .disabled(app.ending || app.session.lines.isEmpty || app.shownProject != nil || app.importingOpenSession)
                // Nothing about podcasts shows unless podcast mode is on or this session was recorded.
                if podcastMode || app.hasEpisode {
                    Button("Export Episode…") { app.exportEpisode() }
                        .disabled(app.ending || app.isListening || !app.hasEpisode || app.shownProject != nil)
                }
                Divider()
                CardFrequencyPicker(session: app.session)
                LanguagePicker(session: app.session, listening: app.isListening)
                Button(app.shownProject == nil ? "Ask Theseus…" : "Ask About This Project…") { app.focusAskRequest += 1 }
                    .keyboardShortcut("k", modifiers: [.command])
                    .disabled(app.importOnScreen)
                // The global hotkey takes this shortcut first; the menu shows it.
                // Asking out loud needs the keys held while speaking, so choosing it from the menu shows how.
                Button("Ask Out Loud (Hold)") { app.showAskHint() }
                    .keyboardShortcut(.space, modifiers: [.control, .option])
            }
            // For developers only (DEVELOPER.md, "Developer-only UI"): hidden unless turned on in Settings.
            if showDeveloper {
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
        }
        Settings { SettingsView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) { ImportNotice.shared.listen() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare SwiftPM executable rather than a bundle.
        NSApp.setActivationPolicy(TestLaunch.isOn ? .accessory : .regular)
        if TestLaunch.isOn {
            NSApp.windows.forEach { $0.orderBack(nil) }   // behind whatever the person at the Mac is doing
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        // `--appearance light|dark`, for screenshots whatever the Mac is set to.
        if let i = CommandLine.arguments.firstIndex(of: "--appearance"), i + 1 < CommandLine.arguments.count {
            NSApp.appearance = NSAppearance(named: CommandLine.arguments[i + 1] == "dark" ? .darkAqua : .aqua)
        }
    }
    /// Recordings are still imported with the window closed; the Dock icon brings it back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        guard let app = AppModel.shared, app.imports.hasWork else { return true }
        app.windowClosed()
        return false
    }
}

/// App-wide state: the open session, the transcriber, the hotkey and replay.
@MainActor
final class AppModel: ObservableObject {
    /// For the app delegate, which SwiftUI makes on its own.
    private(set) static weak var shared: AppModel?
    @Published private(set) var session: Session { didSet { connectMicrophone(); watchSession() } }
    let transcriber = Transcriber()
    /// Saves the audio in podcast mode, on its own: it runs whether or not the transcriber does.
    let recorder = EpisodeRecorder()
    /// The session whose episode is being exported (the Export Episode sheet).
    @Published var exporting: EpisodeTarget?
    @Published var focusAskRequest = 0
    /// Shown under the cards for a few seconds: how to ask out loud (after the menu item, or a hold that heard nothing).
    @Published private(set) var askHint: String?
    private var askHintTask: Task<Void, Never>?
    /// The mic was off when Ask was held, so it goes off again once the question is sent.
    private var askStartedMic = false
    @Published var showRecapRequest = 0
    @Published var showOutlineRequest = 0
    enum MapZoom { case `in`, out, fit }
    /// View > Zoom In, Zoom Out, Zoom to Fit.
    let mapZoom = PassthroughSubject<MapZoom, Never>()
    /// For recordings (ProjectTour.swift): the topic to click on the map, by its place among those also discussed elsewhere.
    let mapTopic = PassthroughSubject<Int, Never>()
    /// Test launches: a step of `showProject` for a view that keeps its own state.
    let tourStep = PassthroughSubject<(name: String, n: Int), Never>()
    @Published private(set) var replayingTranscript = false
    /// Sessions that were ended or left: running calls land, then the map gets its final pass.
    @Published private var finishing: [Session] = []
    /// The open session is one of them.
    var ending: Bool { finishing.contains { $0 === session } }
    /// `--playback`: a saved run is being shown as it happened (no API calls).
    @Published private(set) var playingBack = false
    @Published var replaySpeed: Double = 2

    private var hotKey: GlobalHotKey?
    private var replayTask: Task<Void, Never>?
    var cancellables = Set<AnyCancellable>()

    // Importing recordings (ImportModel.swift)
    let imports: ImportQueue
    /// Projects that imported sessions went to and that weren't compared since.
    var importedInto: Set<String> = []
    /// Recordings that were added and not confirmed yet: the import sheet is open while there are any.
    @Published var importDrafts: [ImportDraft] = []
    /// What is spoken in all of them.
    @Published var importLanguage = SessionLanguage.preferred
    /// The id of the project all of them go to.
    @Published var importProject: String?
    /// The list of all imports is open.
    @Published var showsImports = false
    /// The session that is opened next shows its recap: an import that was just finished.
    var recapOnOpen = false

    /// Something to tell the user about a shared session.
    @Published var notice: (title: String, text: String)?

    /// Past sessions, newest first (the sidebar).
    @Published private(set) var library: [SessionSummary] = []

    /// By name (the sidebar).
    @Published private(set) var projects: [Project] = []
    /// The id of the project whose page is shown instead of the open session. The session stays open behind it.
    @Published var openProject: String? { didSet { if openProject != nil { cameFrom = nil } } }
    /// The id of the project whose page the open session was opened from: the way back. One step, not a history.
    @Published private(set) var cameFrom: String?
    @Published var projectSheet: ProjectSheet?
    @Published var deletingProject: Project?
    /// A place in the open session's transcript to go to.
    @Published var jump: TranscriptJump?
    /// Listening has hidden the transcript, which comes back on pause. Kept here: the session's view goes away while a
    /// project's page is shown.
    var transcriptHiddenForFocus = false
    var answerStores: [String: ProjectAnswers] = [:]
    /// Connects finished sessions to the earlier ones of their project.
    let filer = ProjectFiler()
    /// Where each project's page was left.
    @Published var projectPlaces: [String: ProjectPlace] = [:]
    /// How far down it was. Not announced: it changes with every step of a scroll.
    var projectScrolls: [String: ScrollPlace] = [:]

    init() {
        // `--env-file <path>`: take the API key from a .env file and never read the Keychain. Dev builds
        // are re-signed on every build, so a Keychain read would ask for permission each time.
        if let i = CommandLine.arguments.firstIndex(of: "--env-file"), i + 1 < CommandLine.arguments.count {
            APIKeys.loadDotEnv(URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            Credentials.useKeychain = false
        }
        // The language menus list what the recognizer on this Mac supports.
        Task { await LanguageChoices.shared.load() }
        // `--input-file <audio>` feeds a recording into the live speech path instead of the mic (`--input-speed N`).
        if let i = CommandLine.arguments.firstIndex(of: "--input-file"), i + 1 < CommandLine.arguments.count {
            let speed = CommandLine.arguments.firstIndex(of: "--input-speed").flatMap { j in
                j + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[j + 1]) : nil } ?? 1
            Transcriber.fileInput = (URL(fileURLWithPath: CommandLine.arguments[i + 1]), speed)
        }
        if let i = CommandLine.arguments.firstIndex(of: "--profile"), i + 1 < CommandLine.arguments.count {
            EngineProfile.override = EngineProfile.named(CommandLine.arguments[i + 1])
        }
        if let i = CommandLine.arguments.firstIndex(of: "--library"), i + 1 < CommandLine.arguments.count {
            Session.libraryOverride = URL(fileURLWithPath: CommandLine.arguments[i + 1]).standardizedFileURL
        }
        imports = ImportQueue()
        // `--open <folder>` (e.g. make open RUN=runs/x) shows a past run.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--open"), i + 1 < args.count,
           let s = Session.open(dir: URL(fileURLWithPath: args[i + 1]).standardizedFileURL, review: true) {
            session = s
        } else if let last = SessionSummary.all(in: Session.root).first, Date().timeIntervalSince(last.updatedAt) < 30 * 60,
                  !FileManager.default.fileExists(atPath: last.path + "/" + ImportState.file),   // a recording made just now isn't a conversation to go on with
                  let s = Session.open(dir: URL(fileURLWithPath: last.path)) {
            // Relaunched in the middle of a conversation (after a quit or a crash): carry on with it.
            session = s
        } else {
            // Otherwise a fresh session; past ones are in the sidebar, and Listen continues one that is opened.
            session = Session.create(language: .preferred)
        }
        transcriber.onUtterance = { [weak self] text, source, speaker, startedAt in
            self?.session.addUtterance(text, source: source, speaker: speaker, startedAt: startedAt)
        }
        connectMicrophone()
        filer.mayRun = { [weak self] in self.map { !$0.isListening } ?? false }
        filer.unfinished = { [weak self] in
            guard let self else { return [] }
            return Set((self.finishing + (self.canEnd ? [self.session] : [])).map(\.meta.id))
        }
        filer.expectsMore = { [weak self] in self?.imports.expects(moreIn: $0) ?? false }
        Self.shared = self
        hotKey = GlobalHotKey(pressed: { [weak self] in
            MainActor.assumeIsolated { self?.askPressed() }
        }, released: { [weak self] in
            MainActor.assumeIsolated { self?.askReleased() }
        })
        refreshLibrary()
        // Menu titles and the toolbar follow whether Theseus is listening. Only that: the level and the words in
        // progress change several times a second, and announcing those here redrew the whole window each time.
        transcriber.$state.removeDuplicates().sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        watchSession()
        // Only when recording starts, stops or fails; the running time is the status line's own.
        recorder.$state.removeDuplicates().sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.recorder.stop() } }.store(in: &cancellables)
        startImports()
        // `--record-frames <dir>` saves a PNG of the window twice a second (stitched into a video with
        // ffmpeg). An app may capture its own window without the Screen Recording permission.
        if let dir = TestLaunch.framesDir { FrameRecorder.shared.start(dir: dir) }
        Task { @MainActor [weak self] in if let self { await TestLaunch.runImportSteps(self) } }
        // `--playback <run folder>` shows a saved run as it happened, for demo recordings with no API calls
        // (`--playback-speed N`, default 2). Pair it with `--record-frames`.
        if let i = args.firstIndex(of: "--playback"), i + 1 < args.count {
            let speed = args.firstIndex(of: "--playback-speed").flatMap { j in j + 1 < args.count ? Double(args[j + 1]) : nil } ?? 2
            let dir = URL(fileURLWithPath: args[i + 1]).standardizedFileURL
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.playback(dir, speed: speed)
            }
        }
        // `--listen` starts the mic on launch (scripted live-audio tests).
        if CommandLine.arguments.contains("--listen") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                await self?.startListening()
            }
        }
    }

    /// The open session asks when the line being said began, to tell a slow question from later talk.
    private func connectMicrophone() {
        session.lineStartedAt = { [transcriber] in transcriber.lineStartedAt }
        transcriber.language = session.language
    }

    /// Before anything is heard: a session with nothing said yet takes the language chosen in Settings or the Session
    /// menu, and the recognizer listens in the session's language. One that has lines keeps its own.
    private func useSessionLanguage() {
        if session.lines.isEmpty { session.setLanguage(.preferred) }
        transcriber.language = session.language
    }

    private var sessionWatch: AnyCancellable?
    /// The Session menu's End and Share depend on whether the open session has any lines, and any new ones
    /// (`canEnd`): announce when either answer changes, so the menu is right without following every line.
    private func watchSession() {
        let opened = session.lines.count
        sessionWatch = session.$lines.map { [$0.isEmpty, $0.count > opened] }.removeDuplicates().dropFirst()
            .sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// The microphone is in use: for the transcript, the recording, or both.
    var isListening: Bool { transcriberIsOn || recorder.isOn }

    private var transcriberIsOn: Bool {
        switch transcriber.state {
        case .listening, .starting, .replaying: return true
        default: return false
        }
    }

    // MARK: Sessions

    func newSession() {
        openProject = nil
        switchTo(Session.create(language: .preferred))
    }

    /// End: something was heard or recorded in this session since it was opened, and it isn't already ending.
    var canEnd: Bool { !ending && (session.linesAddedHere > 0 || session.recordedHere) }

    /// End the session, as on the phone: keep the line being said, stop listening, finish it (`Session.finish`),
    /// then show the recap. The session stays open as it ended; Listen continues it, like any past session.
    func end() {
        guard canEnd else { return }
        openProject = nil   // the recap opens over the session
        recorder.stop()
        if isListening { transcriber.flushPending() }
        stopReplay()
        transcriber.stop()
        finish(session, recap: true)
    }

    private func finish(_ s: Session, recap: Bool) {
        s.stopStartingWork()
        finishing.append(s)
        Task {
            await s.finish()
            finishing.removeAll { $0 === s }
            Project.refresh(sessionAt: s.dir)
            // Still (or again) the open one: reopened fresh. The finished copy saves nothing more, and the new one has
            // heard nothing, so leaving it won't run the final pass again.
            if session === s {
                session = Session.open(dir: s.dir, review: true) ?? Session.create(language: .preferred)
                transcriber.resetSpeakers()
                if recap { showRecapRequest += 1 }
            }
            refreshLibrary()
            filer.file(s.meta.project)
        }
    }

    /// Replaces the open session: stops listening and replay, and starts speaker labels afresh.
    /// A session left without End that heard anything is finished in the background, as End does.
    private func switchTo(_ next: Session) {
        openProject = nil
        cameFrom = nil
        jump = nil
        stopReplay()
        stopListening()
        transcriber.resetSpeakers()
        let old = session
        if imports.session(at: SessionSummary.canonicalPath(old.dir)) === old {
            // Still being made: it goes on without the window.
        } else if old.abandoned {
            old.close()   // replaced by a copy from another device: nothing to finish
        } else if old.winding {
            // Being finished already.
        } else if old.linesAddedHere > 0 {
            finish(old, recap: false)
        } else {
            old.close()
        }
        session = next
        refreshLibrary()
    }

    /// The open session's folder in a newer copy: an import that started, went on or finished.
    func replaceSession(with s: Session) {
        session.close()
        session = s
        transcriber.resetSpeakers()
    }

    func refreshLibrary() {
        library = SessionSummary.all(in: Session.root)
        projects = Project.all()
    }

    /// Open a past session from the library. It opens as it ended (every card shown); listening adds to it.
    /// `recap`: an import opened for the first time shows its recap; not when a line of its transcript was asked for.
    /// `from`: the project to offer the way back to.
    func open(_ s: SessionSummary, recap: Bool = true, from project: String? = nil) {
        defer { cameFrom = project }
        let onPage = shownProject != nil
        openProject = nil
        // An import opened for the first time since it was finished shows its recap.
        let ready = imports.opened(s.path) && recap
        guard s.path != SessionSummary.canonicalPath(session.dir) else {
            // Behind a project's page the session has no view yet: it shows the recap when it appears.
            if ready { if onPage { recapOnOpen = true } else { showRecapRequest += 1 } }
            return
        }
        if let going = imports.session(at: s.path) {
            // The first thing there is to see in it. (A test launch keeps the settings of whoever is at the Mac.)
            if !TestLaunch.isOn { UserDefaults.standard.set(true, forKey: "showTranscript") }
            return switchTo(going)
        }
        // Left a moment ago and still finishing: show that one. A second copy from disk would miss what is on its way.
        if let old = finishing.first(where: { SessionSummary.canonicalPath($0.dir) == s.path }) { return switchTo(old) }
        guard let next = Session.open(dir: URL(fileURLWithPath: s.path), review: true) else { return }
        recapOnOpen = ready
        switchTo(next)
    }

    func rename(_ s: SessionSummary, to title: String) {
        imports.rename(s.path, to: title)
        if let going = imports.session(at: s.path) { going.rename(title) }
        else if s.path == SessionSummary.canonicalPath(session.dir) { session.rename(title) }
        else if var meta = Files.readJSON(URL(fileURLWithPath: s.path).appendingPathComponent("meta.json"), as: SessionMeta.self) {
            let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return }
            meta.title = t
            Files.writeJSON(meta, to: URL(fileURLWithPath: s.path).appendingPathComponent("meta.json"))
        }
        Project.refresh(sessionAt: URL(fileURLWithPath: s.path))
        refreshLibrary()
    }

    /// A session is about to go to the Trash. If it is the open one, a new one takes its place; a project's page stays.
    func leave(_ dir: URL) {
        guard SessionSummary.canonicalPath(dir) == SessionSummary.canonicalPath(session.dir) else { return }
        let page = openProject
        newSession()
        openProject = page
    }

    /// Moves the session folder to the Trash (recoverable). The open session is replaced by a new one first.
    func trash(_ s: SessionSummary) {
        if let item = imports.item(at: s.path) {
            imports.remove(item.id)
            if item.state != .finished { return }   // that cancels it, which moves it to the Trash
        }
        let url = URL(fileURLWithPath: s.path)
        leave(url)
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        project(of: s)?.forget(session: s.id)
        refreshLibrary()
    }

    // MARK: Sharing with the iPhone

    /// The open session heard something new: it is ended first, so the file holds its last cards and finished map.
    var needsEndToShare: Bool { canEnd || isListening }

    /// Share the open session. One with something new is ended first; its recap then offers Share.
    func shareOpenSession() {
        guard !ending else { return }
        if canEnd { end(); return }
        if isListening { stopListening() }
        share(session.summary)
    }

    /// The system share menu (AirDrop, Messages, …) with the session as one .theseus file.
    func share(_ s: SessionSummary) {
        if imports.isUnfinished(s.path) {
            notice = ("This recording is still being imported", "You can share the session once it is ready.")
            return
        }
        do {
            let url = try SessionFile.export(dir: URL(fileURLWithPath: s.path))
            guard let window = NSApp.keyWindow ?? NSApp.mainWindow, let view = window.contentView else { return }
            let at = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            let inside = view.bounds.contains(at) ? at : CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            NSSharingServicePicker(items: [url]).show(relativeTo: CGRect(origin: inside, size: CGSize(width: 1, height: 1)),
                                                      of: view, preferredEdge: .minY)
        } catch {
            notice = ("Couldn't share this session", error.localizedDescription)
        }
    }

    /// A .theseus file was opened: save it to the library and show it, ready for Listen to continue.
    func receive(_ url: URL) {
        if Self.isRecording(url) { addFiles([url]); return }   // Open With in Finder
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            guard let data = try? Data(contentsOf: url) else { throw SessionFile.Problem.damaged }
            let file = try SessionFile.decode(data)
            let busy = isListening || ending
            if busy, file.meta.id == session.meta.id {
                notice = ("This session is open and listening", "End it first, then open the file again.")
                return
            }
            let got = try file.install()
            Project.refresh(sessionAt: got.dir)
            refreshLibrary()
            filer.file(Files.readJSON(got.dir.appendingPathComponent("meta.json"), as: SessionMeta.self)?.project)
            let title = SessionSummary.load(dir: got.dir)?.displayTitle ?? file.meta.title
            if busy {
                notice = ("Session added", "“\(title)” is in the sidebar. This session keeps listening.")
                return
            }
            guard let next = Session.open(dir: got.dir, review: true) else { throw SessionFile.Problem.damaged }
            openProject = nil
            switchTo(next)
            if got.outcome == .separate { notice = Self.separateNotice(title) }
        } catch {
            notice = ("Couldn't open “\(url.lastPathComponent)”", error.localizedDescription)
        }
    }

    private static func separateNotice(_ title: String) -> (title: String, text: String) {
        ("Saved as a separate session", "The copy on this Mac was continued too, so both are kept. This one is “\(title)”.")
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
        switchTo(s)
    }

    // MARK: Listening

    func toggleListening() {
        if isListening { return stopListening() }
        // On a project's page, Listen starts its next session.
        if let p = shownProject {
            // An empty session behind the page may have been prepared for this: opening another would throw its outline away.
            // One that is an import with no lines yet isn't free.
            if session.lines.isEmpty, !importingOpenSession, !session.recordedHere, !EpisodeAudio.exists(in: session.dir), !session.winding, !session.abandoned,
               session.meta.project == nil || session.meta.project == p.id { openProject = nil } else { newSession() }
            Project.put(sessionAt: session.dir, in: p.id)
        }
        Task { await startListening() }
    }

    /// Listen, or Record in podcast mode. The recording comes first and doesn't wait for speech recognition.
    private func startListening() async {
        guard !importingOpenSession else { return }
        if PodcastMode.isOn {
            let s = session
            if let problem = await recorder.start(in: s.dir) {
                NSLog("[Theseus] Can't record: %@", problem)
                if TestLaunch.isOn { return }   // an alert would bring a background test to the front
                notice = ("Theseus can’t record", problem + "\n\nTo listen without recording, turn off Podcast mode in Settings.")
                return
            }
            guard s === session, recorder.isOn else { return }   // stopped, or another session opened, meanwhile
            s.recordedHere = true
        }
        useSessionLanguage()
        await transcriber.startMic()
    }

    private func stopListening() {
        recorder.stop()
        transcriber.stop()
    }

    var listenCommand: String {
        if recorder.isOn { return "Pause Recording" }
        return isListening ? "Pause Listening" : PodcastMode.isOn ? "Start Recording" : "Start Listening"
    }

    // MARK: Podcast episodes

    /// The open session has a recording.
    var hasEpisode: Bool { EpisodeAudio.exists(in: session.dir) }
    var openEpisode: EpisodeTarget? {
        hasEpisode ? EpisodeTarget(dir: session.dir, title: session.summary.displayTitle) : nil
    }

    func exportEpisode() {
        guard !ending, !isListening else { return }
        exporting = openEpisode
    }

    /// ⌃⌥Space held down: everything said until it is let go is a question for Theseus. Starts the mic if it was
    /// off, and stops it again after.
    func askPressed() {
        guard !ending, !importingOpenSession, !session.askHeld else { return }   // ignore key repeat
        askHintTask?.cancel()
        askHint = nil
        openProject = nil   // what is heard and the answer show in the session
        if !transcriberIsOn {
            askStartedMic = true   // only to hear the question: it isn't recorded while the recording is paused
            useSessionLanguage()
            Task { await transcriber.startMic() }
        }
        session.beginAsk(flush: transcriber.flushPending)
        // Silent while recording, or the sound ends up in the episode.
        if !recorder.isOn { NSSound(named: "Tink")?.play() }
    }

    /// ⌃⌥Space let go: the question is sent, and Theseus goes back to listening as before.
    func askReleased() {
        guard session.askHeld else { return }
        let s = session
        Task {
            let sent = await s.endAsk(flush: transcriber.flushPending)
            guard !s.askHeld else { return }   // pressed again meanwhile: still the same question
            if askStartedMic, s === session, transcriberIsOn, !recorder.isOn, !ending { transcriber.stop() }
            askStartedMic = false
            if sent { if !recorder.isOn { NSSound(named: "Pop")?.play() } } else { showAskHint("Nothing heard. Hold ⌃⌥Space while you speak, then let go.") }
        }
    }

    func showAskHint(_ text: String = "Hold ⌃⌥Space while you speak, then let go to ask.") {
        askHintTask?.cancel()
        askHint = text
        askHintTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            askHint = nil
        }
    }

    // MARK: Playback (demo recordings)

    /// Replays a saved run's lines, cards and map edits at their recorded times (divided by `speed`) into a new
    /// session, without calling the model. Developer use: README and demo recordings.
    func playback(_ dir: URL, speed: Double) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let text = (try? String(contentsOf: dir.appendingPathComponent("transcript.jsonl"), encoding: .utf8)) ?? ""
        let lines = text.split(separator: "\n").compactMap { try? decoder.decode(TranscriptLine.self, from: Data($0.utf8)) }
        let cards = (try? decoder.decode([Card].self, from: Data(contentsOf: dir.appendingPathComponent("cards.json")))) ?? []
        let notes = Files.readJSON(dir.appendingPathComponent("notes.json"), as: [ReasoningNote].self) ?? []
        let finalMap = try? decoder.decode(ArgumentMap.self, from: Data(contentsOf: dir.appendingPathComponent("map.json")))
        let editText = (try? String(contentsOf: dir.appendingPathComponent("map-edits.jsonl"), encoding: .utf8)) ?? ""
        let edits: [(at: Date, changes: [[String: Any]], active: String?, current: String?)] = editText.split(separator: "\n").compactMap { raw in
            guard let o = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
                  let at = (o["at"] as? String).flatMap({ ISO8601DateFormatter().date(from: $0) }) else { return nil }
            return (at, o["changes"] as? [[String: Any]] ?? [], o["active_topic"] as? String, o["current"] as? String)
        }
        guard let start = lines.first?.at else { return }
        enum Step { case line(TranscriptLine), card(Card), note(ReasoningNote), map([[String: Any]], String?, String?) }
        var steps: [(Date, Step)] = lines.map { ($0.at, .line($0)) } + cards.map { ($0.createdAt, .card($0)) }
            + notes.filter { !$0.dismissed }.map { ($0.createdAt, .note($0)) } + edits.map { ($0.at, .map($0.changes, $0.active, $0.current)) }
        steps.sort { $0.0 < $1.0 }

        let session = Session.create()
        switchTo(session)
        playingBack = true
        transcriber.playbackState(true)
        replayTask = Task { [weak self] in
            var map = ArgumentMap()
            var clock = start
            for (at, step) in steps {
                let wait = max(0, at.timeIntervalSince(clock)) / max(speed, 0.25)
                clock = max(clock, at)
                try? await Task.sleep(for: .seconds(min(wait, 20)))
                guard let self, !Task.isCancelled, self.session === session else { return }
                switch step {
                case .line(let l): session.playbackLine(l); self.transcriber.playbackHeard()
                case .card(let c): session.playbackCard(c)
                case .note(let n): session.playbackNote(n)
                case .map(let changes, let active, let current):
                    map = map.applying(changes: changes, activeTopic: active, current: current)
                    session.playbackMap(map)
                }
            }
            if let finalMap { session.playbackMap(finalMap) }
            try? await Task.sleep(for: .seconds(3))
            self?.transcriber.playbackState(false)
            self?.playingBack = false
        }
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
        stopListening()
        let lines = ReplayText.utterances(text)
        useSessionLanguage()
        replayingTranscript = true
        replayTask = Task { [weak self] in
            for line in lines {
                guard let self, !Task.isCancelled else { break }
                self.session.addUtterance(line.text, source: .replay, speaker: line.speaker, forceAsk: line.ask)
                // Pace like real speech (~150 words per minute), sped up by replaySpeed.
                let seconds = max(1.0, Double(line.text.wordCount) / 2.5) / max(self.replaySpeed, 0.25)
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
        recorder.stop()
        useSessionLanguage()
        Task { await transcriber.replayAudio(url: url, speed: replaySpeed) }
    }

    func stopReplay() {
        replayTask?.cancel()
        replayTask = nil
        if playingBack { transcriber.playbackState(false) }
        playingBack = false
        replayingTranscript = false
        if transcriber.state == .replaying { transcriber.stop() }
    }
}


/// Developer tool for scripted demos: snapshots the app's main window to numbered PNGs.
@MainActor final class FrameRecorder {
    static let shared = FrameRecorder()
    private var timer: Timer?, filmTimer: Timer?
    private var n = 0
    /// Compressing a picture takes longer than taking it, and the film can't wait for that.
    private let disk = DispatchQueue(label: "film")
    /// Processor time this recorder has used, in seconds. Its pictures are taken and compressed on the main thread, and
    /// that costs more than the app does while listening, so the performance check has to take it out.
    private var spent = 0.0
    private var perf: FileHandle?
    private let began = Date()

    func start(dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { FrameRecorder.shared.snap(dir) }
        }
        if let rate = TestLaunch.filmRate { film(dir.appendingPathComponent("sheet"), rate: rate) }
    }

    /// `--film-sheet <pictures a second>`: pictures of the open sheet, each named with its milliseconds since the start
    /// and drawn as it looks in front.
    private func film(_ dir: URL, rate: Double) {
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let began = Date()
        filmTimer = Timer.scheduledTimer(withTimeInterval: 1 / rate, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard let sheet = NSApp.windows.last(where: { $0.isSheet && $0.isVisible }) else { return }
                TestLaunch.drawInFront(sheet)
                guard let picture = FrameRecorder.shared.picture(sheet) else { return }
                let to = dir.appendingPathComponent(String(format: "%08d.png", Int(Date().timeIntervalSince(began) * 1000)))
                FrameRecorder.shared.disk.async { Self.write(picture, to: to) }
            }
        }
    }

    private func snap(_ dir: URL) {
        let windows = NSApp.windows.filter { $0.isVisible && $0.contentView != nil && ($0.frame.width > 400 || $0.className.contains("Popover")) }
        guard let main = windows.first(where: { !$0.isSheet && $0.frame.width > 600 }) else { return }
        let from = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        n += 1
        save(main, to: dir.appendingPathComponent(String(format: "f%05d.png", n)))
        // A sheet or the Settings window, when one is open: always the latest state, beside the numbered frames.
        for (i, w) in windows.filter({ $0 !== main }).enumerated() { save(w, to: dir.appendingPathComponent("panel-\(i + 1).png")) }
        spent += Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - from) / 1e9
        if n % 10 == 0 { measure(dir) }
    }

    /// Every 5 s, a line in `perf.csv` beside the frames: the processor time of the whole app so far, the part of it
    /// this recorder used, the app's memory footprint, and how busy the whole Mac has been (processor ticks in use and
    /// idle, all cores, everything running). `tools/test-report.py` checks them against the targets (DEVELOPER.md,
    /// "Testing"). Pictures for `--film-sheet` are not counted.
    private func measure(_ dir: URL) {
        if perf == nil {
            let url = dir.appendingPathComponent("perf.csv")
            try? Data("frame,seconds,cpu_seconds,recorder_cpu_seconds,footprint_mb,mac_busy_ticks,mac_idle_ticks\n".utf8).write(to: url)
            perf = try? FileHandle(forWritingTo: url)
            _ = try? perf?.seekToEnd()
        }
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        let megabytes = ok == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
        var mac = host_cpu_load_info()
        var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &mac) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &size) }
        }
        let (user, system, idle, nice) = mac.cpu_ticks
        let line = String(format: "%d,%.1f,%.3f,%.3f,%.1f,%u,%u\n", n, Date().timeIntervalSince(began),
                          Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e9, spent, megabytes,
                          user &+ system &+ nice, idle)
        try? perf?.write(contentsOf: Data(line.utf8))
    }

    private func save(_ window: NSWindow, to url: URL) {
        if let flat = picture(window) { Self.write(flat, to: url) }
    }

    private func picture(_ window: NSWindow) -> CGImage? {
        // Corners, and vibrant areas in a cached display, come out see-through; flatten onto the window's
        // plain colour so every frame is opaque (a GIF made from them otherwise shows holes).
        // Always the window's own size: while Mission Control shrinks the window, the window server's picture shrinks
        // too, and frames of different sizes don't make a video.
        let width = Int(window.frame.width * window.backingScaleFactor), height = Int(window.frame.height * window.backingScaleFactor)
        guard let cg = (screenIsLocked ? nil : together(window) ?? composited(window)) ?? cached(window),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let dark = window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        ctx.setFillColor(CGColor(gray: dark ? 0.12 : 1, alpha: 1))
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.fill(whole)
        ctx.draw(cg, in: whole)
        return ctx.makeImage()
    }

    nonisolated private static func write(_ picture: CGImage, to url: URL) {
        try? NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])?.write(to: url)
    }

    /// While the screen is locked the window server's picture of a window is blank, so the views are drawn instead.
    private var screenIsLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// The window as the window server draws it, glass and toolbar symbols included. An app may read its own windows
    /// without the Screen Recording permission. The call is no longer in the SDK (its replacement, ScreenCaptureKit,
    /// always needs the permission), so it is looked up by name; nil if a later system drops it.
    private func composited(_ window: NSWindow) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        // kCGWindowListOptionIncludingWindow; kCGWindowImageBoundsIgnoreFraming | kCGWindowImageBestResolution
        return unsafeBitCast(f, to: Capture.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 | 1 << 3)?.takeRetainedValue()
    }

    /// A window as people see it: the main window with its open sheet or popover, and a popover with the window it
    /// belongs to behind it, as its glass is nearly black in a picture of its own. nil: it has neither.
    private func together(_ window: NSWindow) -> CGImage? {
        let front = window.sheets + (window.childWindows ?? []).filter(\.isVisible)
        guard let behind = window.isSheet ? nil : window.parent ?? (front.isEmpty ? nil : window) else { return nil }
        typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?
        var ids: [UnsafeRawPointer?] = ((behind === window ? front : [window]) + [behind]).map { UnsafeRawPointer(bitPattern: UInt($0.windowNumber)) }
        guard let screen = NSScreen.screens.first, let list = CFArrayCreate(nil, &ids, ids.count, nil),
              let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { return nil }
        var area = window.frame
        area.origin.y = screen.frame.maxY - area.maxY   // from the top of the main screen
        return unsafeBitCast(f, to: Capture.self)(area, list, 1 << 3)?.takeRetainedValue()
    }

    /// The window's views drawn again: glass, and symbols on it, can be missing.
    private func cached(_ window: NSWindow) -> CGImage? {
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.cgImage
    }
}
