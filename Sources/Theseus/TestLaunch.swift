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
    /// - `play:N`: its play button. Nothing is heard: the sound goes to `join-N.wav` in the frames folder.
    /// - `loudness:on|off`, `wait:SECONDS`, `save:PATH` (Export, without the save panel).
    /// - `shot:NAME`: keeps the sheet as it looks now as `shot-NAME.png` in the frames folder.
    ///
    /// When all are done, `steps.txt` in the frames folder says what happened.
    @MainActor
    static func runExportSteps(_ editor: EpisodeEditor) async {
        guard let dir = framesDir, let i = CommandLine.arguments.firstIndex(of: "--export-steps"), i + 1 < CommandLine.arguments.count else { return }
        var log: [String] = []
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
            case "loudness": editor.evenLoudness = value != "off"
            case "play":
                for s in pick(value) {
                    do {
                        let url = dir.appendingPathComponent("join-\(s.id).wav")
                        log.append("play \(s.id): \(String(format: "%.2f", try await record(editor, s, to: url))) s to \(url.lastPathComponent)")
                    } catch { log.append("play \(s.id): \(error.localizedDescription)") }
                }
            case "save":
                editor.save(to: URL(fileURLWithPath: value))
                while case .saving = editor.phase { try? await Task.sleep(for: .milliseconds(200)) }
                log.append("save: \(editor.phase) \(editor.problem ?? "")")
            case "shot":
                try? await Task.sleep(for: .milliseconds(1500))   // the sheet is saved twice a second
                let to = dir.appendingPathComponent("shot-\(value).png")
                try? FileManager.default.removeItem(at: to)
                try? FileManager.default.copyItem(at: dir.appendingPathComponent("panel-1.png"), to: to)
            default: log.append("unknown step: \(step)")
            }
        }
        try? (log.joined(separator: "\n") + "\n").write(to: dir.appendingPathComponent("steps.txt"), atomically: true, encoding: .utf8)
    }

    /// Presses a suggestion's play button with the player's output going to a file instead of the speakers.
    /// Returns the seconds written.
    @MainActor
    private static func record(_ editor: EpisodeEditor, _ s: EditSuggestion, to url: URL) async throws -> Double {
        let engine = editor.player.engine
        editor.player.stop()
        if !engine.isInManualRenderingMode {
            try engine.enableManualRenderingMode(.offline, format: AVAudioFormat(standardFormatWithSampleRate: EpisodeLevels.sampleRate, channels: 2)!, maximumFrameCount: 4800)
        }
        editor.togglePreview(s)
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
}
