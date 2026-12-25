import AVFoundation
import AppKit

/// How the app behaves when a script runs it (`--record-frames`): it stays in the background, never offers to reopen
/// windows, quits cleanly on SIGTERM, and writes a crash to `crash.txt` in the frames folder instead of leaving macOS
/// to show "Theseus quit unexpectedly" to whoever is using the Mac. A normal launch is not affected.
enum TestLaunch {
    static let framesDir: URL? = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--record-frames"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1])
    }()
    static var isOn: Bool { framesDir != nil }
    /// `--show <what>`: opened on launch, for a screenshot. Most are in RootView; a popover opens itself.
    static func shows(_ what: String) -> Bool {
        let args = CommandLine.arguments
        guard isOn, let i = args.firstIndex(of: "--show"), i + 1 < args.count else { return false }
        return args[i + 1] == what
    }
    /// `--film-sheet 5` (with `--record-frames`): five pictures a second of the open sheet, for the demo GIF.
    static var filmRate: Double? {
        let args = CommandLine.arguments
        guard isOn, let i = args.firstIndex(of: "--film-sheet"), i + 1 < args.count, let rate = Double(args[i + 1]), rate > 0 else { return nil }
        return min(rate, 30)
    }

    /// Controls in this window look as they do in the front window, though the app stays in the background and never
    /// takes the focus. Only once the window is on screen: before that AppKit relies on the real answers.
    @MainActor static func drawInFront(_ window: NSWindow) {
        guard !drawnInFront.contains(window.windowNumber) else { return }
        drawnInFront.insert(window.windowNumber)
        let own: AnyClass = type(of: window)
        for name in ["isKeyWindow", "isMainWindow", "hasKeyAppearance", "hasMainAppearance", "_hasActiveAppearance", "_hasActiveControls"] {
            let selector = NSSelectorFromString(name)
            guard let method = class_getInstanceMethod(own, selector) else { continue }
            let yes: @convention(block) (AnyObject) -> Bool = { _ in true }
            class_replaceMethod(own, selector, imp_implementationWithBlock(yes), method_getTypeEncoding(method))
        }
        for note in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] { NotificationCenter.default.post(name: note, object: window) }
    }
    @MainActor private static var drawnInFront = Set<Int>()

    nonisolated(unsafe) private static var crashFile: Int32 = 2
    nonisolated(unsafe) private static var terminate: DispatchSourceSignal?

    /// Before the app starts.
    static func prepare() {
        guard let dir = framesDir else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // As if passed on the command line, so it is never saved.
        var domain = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        domain["ApplePersistenceIgnoreState"] = true
        UserDefaults.standard.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)

        unlink(dir.appendingPathComponent("crash.txt").path)
        crashPath = strdup(dir.appendingPathComponent("crash.txt").path)
        NSSetUncaughtExceptionHandler { e in
            TestLaunch.openCrashFile()
            let text = "\(e.name.rawValue): \(e.reason ?? "")\n" + e.callStackSymbols.joined(separator: "\n") + "\n"
            _ = text.withCString { write(TestLaunch.crashFile, $0, strlen($0)) }
            _exit(70)
        }
        for s in [SIGTRAP, SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE] {
            signal(s) { _ in
                TestLaunch.openCrashFile()
                var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 64)
                backtrace_symbols_fd(&frames, backtrace(&frames, 64), TestLaunch.crashFile)
                _exit(70)
            }
        }
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        source.setEventHandler {
            DispatchQueue.main.async { NSApp.terminate(nil) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { _exit(71) }   // the main thread is stuck
        }
        source.resume()
        terminate = source
    }

    nonisolated(unsafe) private static var crashPath: UnsafeMutablePointer<CChar>?
    private static func openCrashFile() {
        guard let crashPath else { return }
        let fd = open(crashPath, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        if fd >= 0 { crashFile = fd }
    }
}

extension TestLaunch {
    /// `--export-steps "suggest,shot:found,play:1,cut:all,shot:cut,save:/tmp/episode.m4a"`: what a person would do in
    /// the Export Episode sheet, one step after another, for tests (only with `--record-frames`; open the sheet with
    /// `--show export`). Each step calls what its button calls.
    ///
    /// - `suggest`: Suggest Edits, and waits for the answer.
    /// - `cut:N`, `uncut:N`, `cut:all`: the Cut button of suggestion N (from 1).
    /// - `focus:N` (`focus:none`): chooses suggestion N, as a click on its row does. `key:up`, `key:down`: the one
    ///   before or after. `context:S`: the seconds played either side.
    /// - `play:N`: its Original and With Cut buttons. Nothing is heard: the sound goes to `original-N.wav` and
    ///   `with-cut-N.wav` in the frames folder.
    /// - `edge-start:S`, `edge-end:S`: drags an edge of the chosen suggestion to S, snapping as a drag does.
    ///   `step-start:±1`, `step-end:±1`: its word buttons. `edge-reset`: Reset to Suggested.
    /// - `zoom:in|out|all|focus` or `zoom:FACTOR`, `scroll:S`, `nudge:S` (the arrow keys), `words` (Show Words, and
    ///   waits for them), `sheet` (the sheet's size, and whether it can be resized).
    /// - `chapters` (the Chapters… button, and waits for the list), `chapter-title:N=TITLE`, `chapter-remove:N`,
    ///   `chapters-reset`, `chapters-save:PATH`, `chapters-cancel` and `chapters-close` (its buttons). Each writes the list to the log.
    /// - `loudness:on|off`, `wait:SECONDS`, `save:PATH` (Export, without the save panel).
    /// - `shot:NAME`: keeps the sheet as it looks now as `shot-NAME.png` in the frames folder, and a sheet over it as
    ///   `shot-NAME-2.png`.
    /// - `mute`: from here on the play buttons use the real output, turned down by 80 dB so that nobody hears it.
    /// - `press:play` (or `key:space`): the play button, as a click presses it. `original:N`, `with-cut:N`:
    ///   suggestion N's two listen buttons.
    /// - `sound`: waits for sound to reach the output and says how long after the last press that was.
    ///   `ended`: waits for it to stop by itself. All take a limit in seconds (30).
    /// - `seek:S` (a click on the waveform at S), `trim-start:S`, `trim-end:S`, `suggest-start` (Suggest Edits, without waiting),
    ///   `save-start:PATH` (Export, without waiting), `close` (as when the sheet closes), `state`.
    ///
    /// When all are done, `steps.txt` in the frames folder says what happened, and the longest the main thread made
    /// anything wait.
    @MainActor
    static func runExportSteps(_ editor: EpisodeEditor) async {
        guard let dir = framesDir, let i = CommandLine.arguments.firstIndex(of: "--export-steps"), i + 1 < CommandLine.arguments.count else { return }
        var log: [String] = []
        let heard = Heard()
        let stalls = Stalls()
        var pressed = Date()
        func pick(_ n: String) -> [EditSuggestion] {
            n == "all" ? editor.suggestions : Int(n).flatMap { editor.suggestions.indices.contains($0 - 1) ? [editor.suggestions[$0 - 1]] : nil } ?? []
        }
        for step in CommandLine.arguments[i + 1].split(separator: ",") {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            let value = parts.count > 1 ? parts[1] : ""
            switch parts[0] {
            case "wait": try? await Task.sleep(for: .seconds(Double(value) ?? 1))
            case "suggest":
                let began = Date()
                editor.suggestEdits()
                while editor.finding.isBusy { try? await Task.sleep(for: .milliseconds(200)) }
                log.append(String(format: "suggest: %@, %d suggestions, %.0f s", "\(editor.finding)", editor.suggestions.count, Date().timeIntervalSince(began)))
                for s in editor.suggestions { log.append(String(format: "  %@ %.2f-%.2f", s.id, s.start, s.end)) }
            case "cut", "uncut":
                for s in pick(value) { editor.setCut(s, parts[0] == "cut") }
                log.append("\(step): \(editor.accepted.count) cut, episode \(String(format: "%.2f", editor.episodeLength)) s")
            case "loudness":
                editor.evenLoudness = value != "off"
                log.append("\(step)")
            case "play":
                for s in pick(value) {
                    for (what, name) in [(EpisodeEditor.Listen.original, "original"), (.withCut, "with-cut")] {
                        do {
                            let url = dir.appendingPathComponent("\(name)-\(s.id).wav")
                            log.append("play \(s.id) \(name): \(String(format: "%.2f", try await record(editor, s, what, to: url))) s to \(url.lastPathComponent)")
                        } catch { log.append("play \(s.id) \(name): \(error.localizedDescription)") }
                    }
                }
            case "focus":
                editor.focus(pick(value).first?.id)
                log.append("\(step): \(where_(editor))")
            case "context":
                editor.context = Double(value) ?? 3
                log.append("\(step): \(where_(editor))")
            case "zoom":
                switch value {
                case "in": editor.zoom(by: 2)
                case "out": editor.zoom(by: 0.5)
                case "all": editor.showWholeEpisode()
                case "focus": editor.showFocused()
                default: editor.zoom(by: Double(value) ?? 1)
                }
                log.append("\(step): \(where_(editor))")
            case "edge-start", "edge-end":
                editor.moveEdge(parts[0] == "edge-start" ? .start : .end, to: Double(value) ?? 0, snap: 0.08)
                editor.edgesMoved()
                log.append("\(step): \(edges(editor))")
            case "step-start", "step-end":
                editor.stepEdge(parts[0] == "step-start" ? .start : .end, by: Int(value) ?? 1)
                log.append("\(step): \(edges(editor))")
            case "edge-reset":
                editor.resetEdges()
                log.append("\(step): \(edges(editor))")
            case "scroll":
                editor.scroll(by: Double(value) ?? 0)
                log.append("\(step): \(where_(editor))")
            case "nudge":
                editor.nudge(by: Double(value) ?? 0.1)
                log.append("\(step): \(where_(editor))")
            case "key":
                pressed = Date()
                switch value {
                case "space": editor.togglePlay()
                case "up": editor.focusNext(by: -1)
                case "down": editor.focusNext(by: 1)
                case "left": editor.nudge(by: -0.1)
                case "right": editor.nudge(by: 0.1)
                default: log.append("unknown key: \(value)")
                }
                log.append("\(step): \(shown(editor)), \(where_(editor))")
            case "words":
                let began = Date()
                editor.showWords()
                while editor.hearingWords != nil { try? await Task.sleep(for: .milliseconds(200)) }
                log.append(String(format: "words: %d in %.0f s", editor.words.count, Date().timeIntervalSince(began)))
            case "chapters":
                let began = Date()
                editor.openChapters()
                while editor.showsChapters, editor.chapters == nil, !editor.heardNothing { try? await Task.sleep(for: .milliseconds(100)) }
                log.append(String(format: "chapters: %.1f s%@", Date().timeIntervalSince(began), listed(editor)))
            case "chapter-title":
                let change = value.split(separator: "=", maxSplits: 1).map(String.init)
                if change.count == 2, let c = chapter(change[0], editor) { editor.setChapterTitle(c.id, change[1]) }
                log.append("\(step)\(listed(editor))")
            case "chapter-remove":
                if let c = chapter(value, editor) { editor.removeChapter(c.id) }
                log.append("\(step)\(listed(editor))")
            case "chapters-reset":
                editor.resetChapters()
                log.append("\(step)\(listed(editor))")
            case "chapters-save":
                do { try editor.saveChapters(to: URL(fileURLWithPath: value)); log.append("\(step)") } catch { log.append("\(step): \(error.localizedDescription)") }
            case "chapters-cancel", "chapters-close":
                editor.closeChapters(keeping: parts[0] == "chapters-close")
                log.append("\(step)\(listed(editor))")
            case "sheet":
                for w in NSApp.windows where w.isSheet {
                    log.append(String(format: "sheet: %.0f x %.0f, %@", w.frame.width, w.frame.height, w.styleMask.contains(.resizable) ? "can be resized" : "fixed size"))
                }
            case "original", "with-cut":
                pressed = Date()
                let what: EpisodeEditor.Listen = parts[0] == "original" ? .original : .withCut
                for s in pick(value) { editor.listen(to: s, what) }
                log.append("\(step): \(shown(editor))")
            case "mute":
                heard.listen(to: editor.player.engine)
                log.append("mute: real output, turned down 80 dB")
            case "press":
                pressed = Date()
                editor.togglePlay()
                log.append("\(step): the buttons show \(shown(editor))")
            case "sound":
                // Waits until sound reaches the output, and says how long after the last press that was.
                let limit = Double(value) ?? 30
                while Date().timeIntervalSince(pressed) < limit, heard.first(after: pressed) == nil { try? await Task.sleep(for: .milliseconds(5)) }
                if let at = heard.first(after: pressed) {
                    log.append(String(format: "sound: %.2f s after the press, at %.2f s of the recording", at.timeIntervalSince(pressed), editor.position))
                } else {
                    log.append(String(format: "sound: NONE in %.0f s (the buttons show %@)", limit, shown(editor)))
                }
            case "ended":
                // Waits until what was pressed has played and stopped by itself.
                let limit = Double(value) ?? 30
                while Date().timeIntervalSince(pressed) < limit, editor.playing != nil { try? await Task.sleep(for: .milliseconds(5)) }
                log.append(String(format: "ended: %@ %.2f s after the press, at %.2f s", editor.playing == nil ? "stopped" : "STILL PLAYING", Date().timeIntervalSince(pressed), editor.position))
            case "seek":
                pressed = Date()
                editor.seek(Double(value) ?? 0)
            case "trim-start": editor.setStart(Double(value) ?? 0)
            case "trim-end": editor.setEnd(Double(value) ?? editor.length)
            case "suggest-start": editor.suggestEdits()
            case "save-start": editor.save(to: URL(fileURLWithPath: value))
            case "close": editor.close()
            case "state":
                let silent = heard.last.map { String(format: "last sound %.1f s ago", Date().timeIntervalSince($0)) } ?? "no sound yet"
                log.append(String(format: "state: %@, player %@, at %.2f s, trimmed %.2f-%.2f, episode %.2f s, %d cut, %@, %@, %@", shown(editor), editor.player.isPlaying ? "running" : "stopped", editor.position, editor.start, editor.end, editor.episodeLength, editor.accepted.count, "\(editor.phase)", "\(editor.finding)", silent))
            case "save":
                editor.save(to: URL(fileURLWithPath: value))
                while case .saving = editor.phase { try? await Task.sleep(for: .milliseconds(200)) }
                log.append("save: \(editor.phase) \(editor.problem ?? "")")
            case "shot":
                try? await Task.sleep(for: .milliseconds(1500))   // the sheet is saved twice a second
                for n in 1...(NSApp.windows.filter { $0.isSheet && $0.isVisible }.count > 1 ? 2 : 1) {
                    let to = dir.appendingPathComponent("shot-\(value)\(n == 1 ? "" : "-\(n)").png")
                    try? FileManager.default.removeItem(at: to)
                    try? FileManager.default.copyItem(at: dir.appendingPathComponent("panel-\(n).png"), to: to)
                }
            default: log.append("unknown step: \(step)")
            }
        }
        log.append(String(format: "main thread: longest wait %.0f ms", stalls.longest * 1000))
        try? (log.joined(separator: "\n") + "\n").write(to: dir.appendingPathComponent("steps.txt"), atomically: true, encoding: .utf8)
    }

    @MainActor
    private static func chapter(_ n: String, _ editor: EpisodeEditor) -> Chapter? {
        guard let i = Int(n), let all = editor.chapters, all.indices.contains(i - 1) else { return nil }
        return all[i - 1]
    }

    @MainActor
    private static func listed(_ editor: EpisodeEditor) -> String {
        guard let all = editor.chapters else { return ": no list\(editor.heardNothing ? ", nothing heard" : "")" }
        return all.map { "\n  \(ChapterList.stamp($0.seconds)) \($0.title)" }.joined()
    }

    /// What the play buttons show now.
    @MainActor
    private static func shown(_ editor: EpisodeEditor) -> String {
        switch editor.playing {
        case .episode: return "Pause on the play button"
        case .original(let id): return "Stop: Original of suggestion \(id)"
        case .withCut(let id): return "Stop: With Cut of suggestion \(id)"
        case nil: return "nothing playing"
        }
    }

    /// The chosen suggestion's edges and the words between them.
    @MainActor
    private static func edges(_ editor: EpisodeEditor) -> String {
        guard let s = editor.focusedSuggestion else { return "none chosen" }
        return String(format: "%.2f-%.2f%@, takes out “%@”, episode %.2f s", s.range.lowerBound, s.range.upperBound, s.adjusted == nil ? " as suggested" : " (suggested \(String(format: "%.2f-%.2f", s.start, s.end)))",
                      editor.talk(around: s).removed, editor.episodeLength)
    }

    /// Where the playhead is, what the waveform shows and which suggestion is chosen.
    @MainActor
    private static func where_(_ editor: EpisodeEditor) -> String {
        String(format: "playhead %.2f s, showing %.2f-%.2f s, chosen %@", editor.position, editor.visible.lowerBound, editor.visible.upperBound, editor.focused ?? "none")
    }

    /// Presses one of a suggestion's listen buttons with the player's output going to a file instead of the speakers.
    /// Returns the seconds written.
    @MainActor
    private static func record(_ editor: EpisodeEditor, _ s: EditSuggestion, _ what: EpisodeEditor.Listen, to url: URL) async throws -> Double {
        let engine = editor.player.engine
        editor.halt()
        if !engine.isInManualRenderingMode {
            try engine.enableManualRenderingMode(.offline, format: AVAudioFormat(standardFormatWithSampleRate: EpisodeLevels.sampleRate, channels: 2)!, maximumFrameCount: 4800)
        }
        editor.listen(to: s, what)
        for _ in 0..<100 where !editor.player.isPlaying { try await Task.sleep(for: .milliseconds(50)) }
        let format = engine.manualRenderingFormat
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false,
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
        guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800) else { return 0 }
        var rounds = 0
        while editor.player.isPlaying, rounds < 4000 {
            try await Task.sleep(for: .milliseconds(15))   // lets the next stretch be scheduled
            guard editor.player.isPlaying else { break }
            _ = try engine.renderOffline(4800, to: b)
            try file.write(from: b)
            rounds += 1
        }
        return Double(file.length) / format.sampleRate
    }

    /// Asks the main thread for an answer every 20 ms and keeps the longest it had to wait: a long one is a window that
    /// didn't respond for that time.
    private final class Stalls: @unchecked Sendable {
        private let lock = NSLock()
        private var worst = 0.0
        private let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))

        init() {
            timer.schedule(deadline: .now(), repeating: .milliseconds(20))
            timer.setEventHandler { [weak self] in
                let asked = Date()
                DispatchQueue.main.async {
                    guard let self else { return }
                    let waited = Date().timeIntervalSince(asked)
                    self.lock.withLock { self.worst = max(self.worst, waited) }
                }
            }
            timer.resume()
        }
        deinit { timer.cancel() }

        var longest: Double { lock.withLock { worst } }
    }

    /// Notes when sound leaves the engine, so a test can tell that a press was followed by sound without anyone hearing
    /// it: the output is turned down by 80 dB, which is silence to a person and still a signal to measure.
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var times: [Date] = []

        @MainActor func listen(to engine: AVAudioEngine) {
            let mixer = engine.mainMixerNode
            mixer.outputVolume = 0.0001
            mixer.removeTap(onBus: 0)
            try? mixer.__installTap(onBus: 0, bufferSize: 1024, format: nil, error: ()) { [weak self] buffer, _ in
                guard let self, let x = buffer.floatChannelData?[0] else { return }
                var top: Float = 0
                for i in 0..<Int(buffer.frameLength) { top = max(top, abs(x[i])) }
                guard top > 1e-9 else { return }
                self.lock.withLock { self.times.append(Date()) }
            }
        }

        func first(after t: Date) -> Date? { lock.withLock { times.first { $0 > t } } }
        var last: Date? { lock.withLock { times.last } }
    }
}
