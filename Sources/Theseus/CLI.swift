import AppKit
import Foundation

/// The app binary doubles as a command-line tool, so tests can run the real engine without the window:
///
///   theseus replay <transcript.txt | recording.m4a> [options]   run the engine on a transcript or recording
///   theseus transcribe <recording> [-o out.txt] [--speakers]     audio file -> text replay file (one utterance per line; --speakers adds "Speaker n:" labels)
///   theseus import <recording> [--out DIR]                       a finished recording -> a session: transcript with speakers, map, claims to check
///   theseus episode <session folder> [-o episode.m4a]             a podcast-mode recording -> the episode, as Export Episode saves it
///   theseus suggest-edits <session folder | recording>           the false starts Suggest Edits would offer to cut
///   theseus chapters <session folder>                            the episode's chapters, made from the map's topics
///   theseus project <new|add|list|index|ask|file|links> --library DIR        sessions grouped in a project, and questions about them
///
/// Replay writes to --out (default: ./runs/<name>-<time>/):
///   events.jsonl   one JSON object per line, call, card and map update, in order
///   summary.md     cards, the final map as an outline, time and cost of each step, and errors
///   calls.jsonl, transcript.jsonl, cards.json, map.json, meta.json   the session files, same as the app's
enum CLI {
    static let usage = """
    Usage:
      theseus replay <file> [options]
          <file>                .txt/.md (one utterance per line; a line that starts with [ask] is a question
                                asked with the Ask button) or an audio file
          --language L          the language of the talk: en (default) | zh | fr | de | ja | ko | es (`theseus languages`)
          --out DIR             where to write the run (default: runs/<name>-<timestamp>); replaces a previous run there
          --force               replace --out even if it isn't a previous run
          --model M             research model (default: claude-opus-5-5)
          --map-model M         argument map and triage model (default: claude-haiku-5-5)
          --card-model M        unprompted-card model (default: the research model, on both profiles)
          --profile P           mac (default: long sessions) | short (the iPhone's ~20-minute chat tuning)
          --proactivity P       off | quiet | balanced (default) | eager
          --outline FILE        outline / agenda text, as in the app
          --speed N             real-time mode at N× (calls take real time, so pacing and latency matter)
                                default is step mode: after each line, wait for every call it triggered,
                                which is deterministic and as fast as the model allows
          --date YYYY-MM-DD     the day the talk took place, for the prompts (default: today)
          --lines A-B           only replay lines A to B (1-based, inclusive)
          --no-map              skip argument-map updates (faster, research cards only)
          --map-step HOW        the live map step: two (a quick call for where the talk is, one for what was argued) | one (both in one call).
                                Default: two with --profile mac, one with --profile short
          --reasoning on|off    reasoning notes (default: on; they need --proactivity eager and the map)
          --card-search WHO     cheap (the map model searches, the card model writes) | card (the card model does both)
          --env-file FILE       read API keys from FILE (default: ./.env if present)
          --title TEXT          the session's title (default: the file's name)
          --library DIR         a session library: the run goes in there, and --project looks there
          --project NAME        put the session in this project, so it can look things up in the project's earlier sessions
          --quiet               don't print progress
      theseus score <run-dir> --reference samples/reference/<clip>.md [--judge model]
          Judges the run's argument map against a coarse reference tree. Writes score.md and score.json.

      theseus import <audio> [options]
          Makes a session from a finished recording: the transcript with speakers, the argument map and a list of claims
          worth checking. No cards and no web searches. Much faster than the talk. Writes the same files as replay. Run it
          again with the same --out to carry on with an import that was stopped. The recording is only read.
          --out DIR             where to write the session (default: runs/<name>-<timestamp>)
          --date YYYY-MM-DD     the day it was recorded (default: what the file says)
          --title TEXT          the session's title (default: the file's name)
          --language L          what is spoken in it, as for replay. Carrying on keeps the one it started with
          --force               start over in --out, replacing the run there
          --env-file FILE, --quiet   as for replay

      theseus transcribe <audio> [-o out.txt] [--speakers] [--language L]
          Transcribes on-device (SpeechAnalyzer), faster than real time. Also writes <out>.timed.jsonl.
          --speakers tells the voices apart, as import does: a new line wherever the voice changes, "Speaker n:" in front.
          --language as for replay.

      theseus languages
          Lists the languages a session can be held in: its id for --language, its name, the recognizer's locale,
          whether the recognizer on this Mac supports it and whether its speech model is installed. No model calls.

      theseus episode <session-dir> [-o episode.m4a] [--start S] [--end S] [--as-recorded]
          Exports a podcast-mode recording as the app does: takes joined, trimmed to S seconds, loudness evened out
          (--as-recorded leaves the loudness alone). No model calls.

      theseus suggest-edits <session-dir | audio file> [-o edited.m4a] [--as-recorded] [--json FILE]
          Finds the places where a speaker breaks off and starts again, as Suggest Edits does in the Export Episode
          sheet: transcribes on-device, sends the text (never the audio) to Claude and checks the answers. Prints each
          suggestion (time, length, the words cut, the words after) and the cost. -o writes the episode with all of
          them cut. Nothing in the session folder is changed.
          --words FILE          use a timed transcript saved earlier instead of transcribing
          --save-words FILE     save the timed transcript; --transcript FILE saves the text as Claude sees it
          --no-call             stop before calling Claude (free)
          --env-file FILE       read the API key from FILE (default: ./.env if present)

      theseus chapters <session-dir> [-o chapters.txt] [--start S] [--end S] [--no-cuts]
          Prints the episode's chapters (time and title, one a line, for Apple Podcasts and Spotify), made from the map's
          topics as the Export Episode sheet makes them: with the suggestions cut there left out, and the titles edited
          there. Transcribes on-device unless the session has its words saved. No model calls. Nothing in the session
          folder is changed.
          --start S, --end S    the trimmed ends, in seconds of the recording
          --no-cuts             for an episode with nothing cut out, as `theseus episode` exports it
          --words FILE          use a timed transcript saved earlier; --save-words FILE saves it
          --explain             also print where each topic starts in the recording and the words said there

      theseus project new <name> --library DIR                   makes a project and prints its id
      theseus project add <project> <session-dir>… --library DIR puts saved sessions in it
      theseus project list | index <project> --library DIR       the projects; what one remembers of its sessions
      theseus project ask <project> "<question>"… --library DIR  answers from its sessions, as the project page does
      theseus project file | links | themes <project> --library DIR   connects its sessions, oldest first (costs a few cents each); lists what was connected; its themes as the page shows them
          <project>             its name or its id
          --model M, --map-model M, --env-file FILE   as for replay
    """

    /// Returns true if the arguments asked for a CLI command (and it ran); false to start the app.
    static func runIfRequested() -> Bool {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let cmd = args.first, ["replay", "import", "transcribe", "score", "episode", "suggest-edits", "chapters", "project", "languages", "help", "--help", "-h"].contains(cmd) else { return false }
        if !["replay", "import", "transcribe", "score", "episode", "suggest-edits", "chapters", "project", "languages"].contains(cmd) { print(usage); exit(0) }

        NSApplication.shared.setActivationPolicy(.prohibited)
        Credentials.useKeychain = false   // key comes from .env / the environment; never prompt for Keychain access
        Task { @MainActor in
            let code: Int32
            do {
                switch cmd {
                case "replay": code = try await replay(Array(args.dropFirst()))
                case "import": code = try await importRecording(Array(args.dropFirst()))
                case "score": APIKeys.loadDotEnv(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".env")); code = try await score(Array(args.dropFirst()))
                case "episode": code = try await episode(Array(args.dropFirst()))
                case "suggest-edits": code = try await suggestEdits(Array(args.dropFirst()))
                case "chapters": code = try await chapters(Array(args.dropFirst()))
                case "project": code = try await project(Array(args.dropFirst()))
                case "languages": code = await languages()
                default: code = try await transcribe(Array(args.dropFirst()))
                }
            } catch {
                FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
                code = 1
            }
            exit(code)
        }
        RunLoop.main.run()
        return true
    }

    // MARK: Argument parsing

    struct Options {
        var positional: [String] = []
        var flags: [String: String] = [:]
        var switches: Set<String> = []
        func value(_ k: String) -> String? { flags[k] }
    }

    static func parse(_ args: [String], switches known: Set<String>) throws -> Options {
        var o = Options()
        var i = 0
        while i < args.count {
            let a = args[i]
            if a.hasPrefix("-") {
                let key = a.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                if known.contains(key) { o.switches.insert(key) } else {
                    guard i + 1 < args.count else { throw LLMError(kind: .api, message: "\(a) needs a value.\n\n\(usage)") }
                    o.flags[key] = args[i + 1]
                    i += 1
                }
            } else {
                o.positional.append(a)
            }
            i += 1
        }
        return o
    }

    static func loadEnv(_ o: Options) {
        if let f = o.value("env-file") { APIKeys.loadDotEnv(URL(fileURLWithPath: f)) }
        APIKeys.loadDotEnv(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".env"))
    }

    /// `--language`: English when it isn't given. Throws for one that isn't offered.
    static func language(_ o: Options) throws -> SessionLanguage {
        guard let name = o.value("language") else { return .english }
        guard let l = SessionLanguage.matching(name) else {
            let known = SessionLanguage.tested.map { "\($0.id) (\($0.name))" }.joined(separator: ", ")
            throw LLMError(kind: .api, message: "Unknown --language \(name). Use one of: \(known).")
        }
        return l
    }

    /// `theseus languages`: what a session can be held in, and what this Mac's recognizer makes of each.
    static func languages() async -> Int32 {
        let supported = Set(await ModelSetup.supportedLanguages())
        print("id        name                 recognizer  on this Mac")
        for l in SessionLanguage.tested {
            let state = !supported.contains(l) ? "not supported" : await ModelSetup.speechModelInstalled(l) ? "model installed" : "model downloads on first use"
            print(l.id.padding(toLength: 10, withPad: " ", startingAt: 0) + l.name.padding(toLength: 21, withPad: " ", startingAt: 0)
                  + l.recognizer.padding(toLength: 12, withPad: " ", startingAt: 0) + state)
        }
        let kept = await ModelSetup.keptModels()
        print("\nSpeech models kept for this app: \(kept.locales.isEmpty ? "none" : kept.locales.joined(separator: ", ")) (the system allows \(kept.limit) at a time; Theseus gives one back when another language needs the room).")
        return 0
    }

    static func isAudio(_ url: URL) -> Bool {
        !["txt", "md", "text"].contains(url.pathExtension.lowercased())
    }

    // MARK: episode

    @MainActor
    static func episode(_ args: [String]) async throws -> Int32 {
        let o = try parse(args, switches: ["as-recorded"])
        guard let path = o.positional.first else { print(usage); return 2 }
        let dir = URL(fileURLWithPath: path)
        let out = URL(fileURLWithPath: o.value("o") ?? o.value("out") ?? dir.appendingPathComponent("episode.m4a").path)
        let began = Date()
        let source = try await EpisodeSource.load(session: dir)
        let cut = source.cut(from: o.value("start").flatMap(Double.init) ?? 0, to: o.value("end").flatMap(Double.init) ?? source.seconds,
                             evenLoudness: !o.switches.contains("as-recorded"))
        guard !cut.frames.isEmpty else { print("Nothing is left between --start and --end."); return 2 }
        try await source.export(cut, to: out)
        let size = EpisodeLevels.blockFrames
        let before = source.levels.loudness(in: (cut.frames.lowerBound / size)..<(cut.frames.upperBound / size)) ?? -.infinity
        for name in source.unreadable { print("Skipped \(name): it can't be read.") }
        print(String(format: "%@: %d takes, %.1f s recorded, %.1f s exported, %.1f LUFS as recorded, made in %.1f s", out.path,
                     EpisodeAudio.takes(in: dir).count, source.seconds, Double(cut.count) / EpisodeLevels.sampleRate, before, Date().timeIntervalSince(began)))
        return 0
    }

    // MARK: suggest-edits

    @MainActor
    static func suggestEdits(_ args: [String]) async throws -> Int32 {
        let o = try parse(args, switches: ["as-recorded", "no-call"])
        guard let path = o.positional.first else { print(usage); return 2 }
        loadEnv(o)
        let input = URL(fileURLWithPath: path)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: input.path, isDirectory: &isFolder) else { print("No such file or folder: \(input.path)"); return 2 }
        let began = Date()
        let source = try await (isFolder.boolValue ? EpisodeSource.load(session: input) : EpisodeSource.load(takes: [input]))
        for name in source.unreadable { print("Skipped \(name): it can't be read.") }

        var words: [TimedWord]
        if let f = o.value("words") {
            words = try JSONDecoder().decode([TimedWord].self, from: Data(contentsOf: URL(fileURLWithPath: f)))
        } else {
            print("Transcribing \(fmtTime(source.seconds)) of audio on-device…")
            words = try await source.words()
            print(String(format: "  %d words in %.0f s", words.count, Date().timeIntervalSince(began)))
        }
        if let f = o.value("save-words") { try JSONEncoder().encode(words).write(to: URL(fileURLWithPath: f)) }
        if o.switches.contains("no-call") {
            // The same transcript, without the call.
            let tidy = EditRules.tidied(words), quiet = EpisodeQuiet(source.levels)
            let text = EditRules.lines(tidy, pauseBefore: { $0 > 0 ? quiet.pause(between: tidy[$0 - 1], and: tidy[$0]) : 0 }).text
            if let f = o.value("transcript") { try text.write(toFile: f, atomically: true, encoding: .utf8) } else { print(text) }
            return 0
        }

        let asked = Date()
        let found = try await EditFinder.find(in: source, words: words)
        if let f = o.value("transcript") { try found.transcript.write(toFile: f, atomically: true, encoding: .utf8) }
        print("\n\(found.suggestions.count) suggested \(found.suggestions.count == 1 ? "edit" : "edits") in \(fmtTime(source.seconds)) of audio:")
        for (n, s) in found.suggestions.enumerated() {
            print(String(format: "%2d. %@  %.1f s  cut: “%@”\n      then: “%@”", n + 1, EpisodeEditor.time(s.start), s.seconds, s.removed, s.then))
        }
        if !found.dropped.isEmpty {
            print("\nDropped by the rules (\(found.dropped.count)):")
            for d in found.dropped {
                print("  - line \(d.proposal.line ?? 0): “\(d.proposal.remove ?? "")” then “\(d.proposal.then ?? "")”: \(d.why.rawValue)")
            }
        }
        let u = found.usage
        print(String(format: "\nCost: $%.3f (%@: %d input, %d output tokens, %.0f s)", u.cost, found.model, u.input + u.cacheRead + u.cacheWrite, u.output,
                     Date().timeIntervalSince(asked)))
        if let f = o.value("json") {
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(found.suggestions).write(to: URL(fileURLWithPath: f))
        }
        if let f = o.value("o") ?? o.value("out") {
            let cut = source.cut(from: 0, to: source.seconds, removing: found.suggestions.map { $0.start...$0.end }, evenLoudness: !o.switches.contains("as-recorded"))
            try await source.export(cut, to: URL(fileURLWithPath: f))
            print(String(format: "%@: %.2f s recorded, %.2f s cut, %.2f s exported", f, source.seconds,
                         found.suggestions.reduce(0) { $0 + $1.seconds }, Double(cut.count) / EpisodeLevels.sampleRate))
        }
        return 0
    }

    // MARK: chapters

    @MainActor
    static func chapters(_ args: [String]) async throws -> Int32 {
        let o = try parse(args, switches: ["no-cuts", "explain"])
        guard let path = o.positional.first else { print(usage); return 2 }
        let dir = URL(fileURLWithPath: path)
        func note(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }   // only the list goes to standard output
        guard let topics = ChapterTopics(session: dir) else { note("This session’s map has no topics to make chapters from."); return 2 }
        let source = try await EpisodeSource.load(session: dir)
        for name in source.unreadable { note("Skipped \(name): it can't be read.") }
        let words: [TimedWord]
        if let f = o.value("words") {
            words = EditRules.tidied(try JSONDecoder().decode([TimedWord].self, from: Data(contentsOf: URL(fileURLWithPath: f))))
        } else if let saved = SavedWords.load(in: dir) {
            words = saved
        } else {
            note("Transcribing \(fmtTime(source.seconds)) of audio on-device…")
            words = EditRules.tidied(try await source.words())
        }
        if let f = o.value("save-words") { try JSONEncoder().encode(words).write(to: URL(fileURLWithPath: f)) }

        let plan = topics.plan(words: words, quiet: EpisodeQuiet(source.levels))
        let edits = o.switches.contains("no-cuts") ? nil : SavedEdits.load(in: dir)
        let removed = edits?.suggestions.filter { edits?.accepted.contains($0.id) ?? false }.map(\.range) ?? []
        let cut = source.cut(from: o.value("start").flatMap(Double.init) ?? 0, to: o.value("end").flatMap(Double.init) ?? source.seconds,
                             removing: removed, evenLoudness: false)
        let changed = SavedChapters.load(in: dir)
        let list = plan.chapters(in: cut, titles: changed.titles, removed: changed.removed)
        if o.switches.contains("explain") {
            for p in plan.parts {
                let at = words.partitioningIndex { ($0.start + $0.end) / 2 >= p.start }
                note("L\(p.visit.from)-\(p.visit.to) \(plan.map.node(p.visit.topic)?.label ?? p.visit.topic)\n   \(EpisodeEditor.time(p.start)) in the recording: "
                    + words[max(0, at - 8)..<at].map(\.text).joined(separator: " ") + " ▸ " + words[at...].prefix(14).map(\.text).joined(separator: " "))
            }
            for n in plan.unplaced { note("L\(n): the place in the recording isn’t clear, so it gets no chapter") }
        }
        print(ChapterList.text(list), terminator: "")
        if let f = o.value("o") ?? o.value("out") { try ChapterList.text(list).write(toFile: f, atomically: true, encoding: .utf8) }
        if list.count < ChapterList.fewest { note("Apple Podcasts and Spotify need at least \(ChapterList.fewest) chapters.") }
        return 0
    }

    // MARK: transcribe

    @MainActor
    static func transcribe(_ args: [String]) async throws -> Int32 {
        let o = try parse(args, switches: ["quiet", "speakers"])
        guard let path = o.positional.first else { print(usage); return 2 }
        let url = URL(fileURLWithPath: path)
        let out = URL(fileURLWithPath: o.value("o") ?? o.value("out") ?? url.deletingPathExtension().path + ".txt")
        let started = Date()
        let language = try language(o)
        var utterances: [TimedUtterance] = []
        if o.switches.contains("speakers") {
            for try await event in Recording.events(from: url, language: language) {
                switch event {
                case .lines(let lines): utterances += lines
                case .progress: break
                case .noVoices(let why): print("Speaker model failed: \(why)"); return 1
                }
            }
        } else {
            utterances = try await Transcriber.transcribeFile(url, language: language)
        }
        let text = utterances.map { u in u.speaker.map { "\($0): \(u.text)" } ?? u.text }
        try (text.joined(separator: "\n") + "\n").write(to: out, atomically: true, encoding: .utf8)
        let timed = out.deletingPathExtension().appendingPathExtension("timed.jsonl")
        let enc = JSONEncoder()
        let lines = try utterances.map { String(decoding: try enc.encode($0), as: UTF8.self) }
        try (lines.joined(separator: "\n") + "\n").write(to: timed, atomically: true, encoding: .utf8)
        let audio = utterances.last?.end ?? 0
        print("Transcribed \(fmtTime(audio)) of audio into \(utterances.count) utterances in \(String(format: "%.1f", Date().timeIntervalSince(started))) s")
        print("  \(out.path)\n  \(timed.path)")
        return 0
    }

    // MARK: replay

    @MainActor
    static func replay(_ args: [String]) async throws -> Int32 {
        let o = try parse(args, switches: ["quiet", "no-map", "force"])
        guard let path = o.positional.first else { print(usage); return 2 }
        loadEnv(o)
        let quiet = o.switches.contains("quiet")
        let input = URL(fileURLWithPath: path)

        guard let profile = EngineProfile.named(o.value("profile") ?? "mac") else {
            print("Unknown --profile (use mac or short)"); return 2
        }
        if let s = o.value("card-search"), !["cheap", "card"].contains(s) { print("Unknown --card-search (use cheap or card)"); return 2 }
        if let s = o.value("map-step"), !["one", "two"].contains(s) { print("Unknown --map-step (use one or two)"); return 2 }
        let config = EngineConfig(researchModel: o.value("model") ?? EngineConfig.defaultResearchModel,
                                  mapModel: o.value("map-model") ?? EngineConfig.defaultMapModel,
                                  cardModel: o.value("card-model") ?? profile.defaultCardModel,
                                  profile: profile, reasoningNotes: o.value("reasoning") != "off",
                                  cheapSearch: o.value("card-search").map { $0 == "cheap" } ?? EngineConfig.defaultCheapSearch,
                                  splitMap: o.value("map-step").map { $0 == "two" })
        let proactivity = Proactivity(rawValue: o.value("proactivity") ?? "balanced") ?? .balanced
        let speed = o.value("speed").flatMap(Double.init)
        let language = try language(o)

        // Utterances with their time offsets (seconds from the start).
        var items: [(text: String, at: Double, speaker: String?, ask: Bool)] = []
        if isAudio(input) {
            if !quiet { print("Transcribing \(input.lastPathComponent) on-device…") }
            for u in try await Transcriber.transcribeFile(input, language: language) { items.append((u.text, u.end, nil, false)) }
        } else {
            // "Name: text" lines (a speaker-labelled transcript) keep their speaker.
            let text = try String(contentsOf: input, encoding: .utf8)
            var t = 0.0
            for u in ReplayText.utterances(text) {
                t += max(1.0, Double(u.text.wordCount) / 2.5)   // ~150 words a minute
                items.append((u.text, t, u.speaker, u.ask))
            }
        }
        if let r = o.value("lines") {
            let parts = r.split(separator: "-").compactMap { Int($0) }
            if parts.count == 2 { items = Array(items[max(0, parts[0] - 1)..<min(items.count, parts[1])]) }
        }
        guard !items.isEmpty else { print("Nothing to replay."); return 2 }
        let base = items.first.map { $0.at - max(1.0, Double($0.text.wordCount) / 2.5) } ?? 0

        let runName = "\(input.deletingPathExtension().lastPathComponent)-\(stamp())"
        let inLibrary = useLibrary(o)
        let outDir = o.value("out").map { URL(fileURLWithPath: $0) }
            ?? (inLibrary ? Session.root.appendingPathComponent(runName) : URL(fileURLWithPath: "runs/\(runName)"))
        let project = o.value("project").flatMap { inLibrary ? findProject($0) : nil }
        if o.value("project") != nil, project == nil { print("No such project; --project needs --library too."); return 2 }
        // Replace a previous run, but never some other folder given by mistake.
        if let contents = try? FileManager.default.contentsOfDirectory(atPath: outDir.path), !contents.isEmpty {
            guard contents.contains("meta.json") || o.switches.contains("force") else {
                print("\(outDir.path) already exists and isn't a previous run (no meta.json). Pick another --out, or pass --force to replace it.")
                return 2
            }
            try FileManager.default.removeItem(at: outDir)
        }
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        var began = Date()
        if let d = o.value("date") {
            guard let day = day(d) else { print("--date needs a day like 2024-01-23"); return 2 }
            began = day
        }
        let manual = ManualClock(start: began)
        let clock: SessionClock = speed.map { ScaledClock(speed: $0, from: began) } ?? manual
        let session = Session.create(title: o.value("title") ?? input.lastPathComponent, dir: outDir, clock: clock, config: config,
                                     tickInterval: speed.map { 2 / $0 }, language: language)
        session.setProactivity(proactivity)
        if let project { Project.put(sessionAt: outDir, in: project.id) }
        if let f = o.value("outline") { session.setOutline(try String(contentsOfFile: f, encoding: .utf8)) }
        let noMap = o.switches.contains("no-map")
        if noMap { session.disableMap = true }

        let recorder = RunRecorder(dir: outDir, start: clock.now(), quiet: quiet)
        session.onEvent = { recorder.record($0) }
        if !quiet {
            print("Replaying \(items.count) utterances (\(fmtTime(items.last!.at - base)) of talk) with \(config.researchModel) + \(config.mapModel), \(speed.map { "\($0)× real time" } ?? "step mode")")
            print("Writing to \(outDir.path)\n")
        }

        let wallStart = Date()
        for item in items {
            if let speed {
                let due = wallStart.addingTimeInterval((item.at - base) / speed)
                let wait = due.timeIntervalSinceNow
                if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
                session.addUtterance(item.text, source: .replay, speaker: item.speaker, forceAsk: item.ask)
            } else {
                manual.set(session.meta.createdAt.addingTimeInterval(item.at - base))
                session.addUtterance(item.text, source: .replay, speaker: item.speaker, forceAsk: item.ask)
                session.tick()
                while session.isBusy { try? await Task.sleep(nanoseconds: 50_000_000) }
            }
        }
        // Let in-flight work finish, then bring the map up to date.
        while session.isBusy { try? await Task.sleep(nanoseconds: 100_000_000) }
        if !noMap { await session.finishMap() }

        recorder.finish(session: session, config: config, wall: Date().timeIntervalSince(wallStart),
                        talk: items.last!.at - base, mode: speed.map { "\($0)× real time" } ?? "step")
        session.close()
        Project.refresh(sessionAt: outDir)
        if !quiet { print("\nSummary: \(outDir.appendingPathComponent("summary.md").path)") }
        return recorder.errors.isEmpty ? 0 : 3
    }

    // MARK: import

    @MainActor
    static func importRecording(_ args: [String]) async throws -> Int32 {
        let o = try parse(args, switches: ["quiet", "force"])
        guard let path = o.positional.first else { print(usage); return 2 }
        loadEnv(o)
        let quiet = o.switches.contains("quiet"), audio = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: audio.path) else { print("No such file: \(audio.path)"); return 2 }
        var date: Date?
        if let d = o.value("date") {
            guard let day = day(d) else { print("--date needs a day like 2024-01-23"); return 2 }
            date = day
        }
        let out = URL(fileURLWithPath: o.value("out") ?? "runs/\(audio.deletingPathExtension().lastPathComponent)-\(stamp())")
        let there = (try? FileManager.default.contentsOfDirectory(atPath: out.path)) ?? []
        let language = try language(o)
        var earlier: ImportRunner?
        if !there.isEmpty {
            guard there.contains("meta.json") else { print("\(out.path) already exists and isn't a run (no meta.json). Pick another --out."); return 2 }
            if o.switches.contains("force") {
                try FileManager.default.removeItem(at: out)
            } else {
                earlier = try ImportRunner(dir: out, audio: audio)
                guard let earlier else { print("\(out.path) holds another run. Pick another --out, or pass --force to replace it."); return 2 }
                if earlier.status == .finished { print("\(out.path) is finished. Pass --force to import the recording again."); return 2 }
            }
        }
        if date == nil { date = await Recording.date(of: audio) }
        let runner = try earlier ?? ImportRunner(audio: audio, dir: out, date: date, title: o.value("title"), language: language)
        let session = runner.session
        if o.value("language") != nil, session.language != language { print("This import was started in \(session.language.name). Pass --force to start over in \(language.name)."); return 2 }
        let recorder = RunRecorder(dir: out, start: session.meta.createdAt, quiet: quiet, carryingOn: earlier != nil)
        session.onEvent = { recorder.record($0) }
        if !quiet { print("\(earlier == nil ? "Importing" : "Carrying on with") \(audio.lastPathComponent) (\(fmtTime(runner.state.seconds)))\nWriting to \(out.path)\n") }

        let news = Task {
            var last = ""
            while !quiet, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                var now = "\(runner.stage.rawValue)"
                if case .waiting(let why) = runner.status { now = "waiting to try again: \(why)" }
                now += ", \(Int(runner.progress * 20) * 5)%"
                if now != last { print("— \(now)\(runner.secondsLeft.map { ", about \(fmtTime($0)) left" } ?? "")") }
                last = now
            }
        }
        await runner.run()
        news.cancel()
        guard runner.status == .finished else {
            if case .stopped(let problem) = runner.status { FileHandle.standardError.write(Data("Stopped: \(problem.localizedDescription)\n".utf8)) }
            print("What is done is kept: run the same command with --out \"\(out.path)\" to carry on.")
            return 3
        }
        let took = runner.state.took
        recorder.finish(session: session, config: EngineConfig(profile: .mac), wall: runner.state.worked, talk: runner.state.seconds, mode: "import",
                        stages: [("transcript, with speakers", "transcript"), ("topics", "topics"), ("points", "points"), ("last pass", "tidy"), ("claims, alongside", "claims")]
                            .compactMap { name, key in took[key].map { (name, $0) } })
        if let why = runner.noVoices { print("The voices couldn't be told apart: \(why)") }
        if !runner.state.declined.isEmpty { print("Claude declined to read \(runner.state.declined.count) lines: \(runner.state.declined.map { "L\($0)" }.joined(separator: ", "))") }
        if !quiet { print("\nSummary: \(out.appendingPathComponent("summary.md").path)") }
        return 0
    }

    private static func day(_ s: String) -> Date? { try? Date(s + "T12:00:00Z", strategy: .iso8601) }

    private static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }

    static func fmtTime(_ s: Double) -> String {
        let t = Int(s.rounded())
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Writes events.jsonl as the run goes and summary.md at the end.
@MainActor
final class RunRecorder {
    let dir: URL
    let start: Date
    let quiet: Bool
    private let events: FileHandle?
    private(set) var errors: [String] = []
    private var calls: [CallRecord] = []
    private var cardLines: [String: Int] = [:]
    private var checks: [(claim: String, outcome: CheckOutcome, dropped: [CardDrop], line: Int)] = []
    private var flags: [(flag: ReasoningFlag, outcome: String, reason: String?)] = []

    /// `carryingOn`: adds to what an earlier process wrote there (`theseus import`).
    init(dir: URL, start: Date, quiet: Bool, carryingOn: Bool = false) {
        self.dir = dir
        self.start = start
        self.quiet = quiet
        let url = dir.appendingPathComponent("events.jsonl")
        if !carryingOn || !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        events = try? FileHandle(forWritingTo: url)
        guard carryingOn else { return }
        _ = try? events?.seekToEnd()
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let log = (try? String(contentsOf: dir.appendingPathComponent("calls.jsonl"), encoding: .utf8)) ?? ""
        calls = log.split(separator: "\n").compactMap { try? decoder.decode(CallRecord.self, from: Data($0.utf8)) }
        errors = calls.compactMap { c in c.errorMessage.map { "L\(c.line) \(c.step): \($0)" } }
    }

    func record(_ e: EngineEvent) {
        var obj: [String: Any] = ["wall": ISO8601DateFormatter().string(from: Date())]
        switch e {
        case .line(let l):
            obj["type"] = "line"; obj["n"] = l.n; obj["t"] = l.at.timeIntervalSince(start); obj["text"] = l.text; obj["ask"] = l.ask
            if !quiet && l.ask { print("  L\(l.n) asks Theseus: \(l.text)") }
        case .callStarted(let kind, let line):
            obj["type"] = "call_start"; obj["kind"] = kind; obj["line"] = line
        case .callFinished(let c):
            obj["type"] = "call_end"; obj["kind"] = c.step; obj["line"] = c.line; obj["seconds"] = c.seconds; obj["outcome"] = c.outcome
            if let err = c.errorMessage { obj["error"] = err; errors.append("L\(c.line) \(c.step): \(err)") }
            calls.append(c)
            if !quiet {
                print(String(format: "  L%-4d %-9@ %5.1fs %@", c.line, c.step as NSString, c.seconds,
                             (c.errorMessage.map { "ERROR \($0)" } ?? c.outcome) as NSString))
            }
        case .checked(let claim, let outcome, let dropped, let evidence, let line):
            obj["type"] = "check"; obj["line"] = line; obj["claim"] = claim; obj["outcome"] = outcome.rawValue
            if !evidence.isEmpty {
                obj["evidence"] = evidence.map { ["url": $0.url, "title": $0.title, "date": $0.date, "passage": $0.passage] }
            }
            checks.append((claim, outcome, dropped, line))
        case .listed(let c, let important, let line):
            obj["type"] = "listed"; obj["line"] = line; obj["label"] = c.label; obj["claim"] = c.text; obj["important"] = important
            if !quiet { print("  L\(line) LISTED \(c.label)") }
        case .card(let c, let line):
            obj["type"] = "card"; obj["line"] = line; obj["origin"] = c.origin.rawValue; obj["kind"] = c.kind.rawValue
            obj["headline"] = c.headline; obj["detail"] = c.detail; obj["about"] = c.about
            obj["verdict"] = c.verdict.rawValue; obj["confidence"] = c.confidence.rawValue
            obj["sources"] = c.sources.map { ["title": $0.title, "url": $0.url, "from_search": $0.fromSearch] as [String: Any] }
            if let q = c.question { obj["question"] = q }
            cardLines[c.id] = line
            if !quiet { print("  L\(line) CARD [\(c.kind.rawValue), \(c.verdict.rawValue), \(c.confidence.rawValue)] \(c.headline)") }
        case .note(let n, let line):
            obj["type"] = "note"; obj["line"] = line; obj["about_line"] = n.line; obj["kind"] = n.kind.rawValue
            obj["headline"] = n.headline; obj["detail"] = n.detail; obj["quote"] = n.quote
            if let f = n.fallacy { obj["fallacy"] = f }
            if let node = n.mapNodeId { obj["map_node_id"] = node }
            if !quiet { print("  L\(line) NOTE [\(n.kind.rawValue)\(n.fallacy.map { ", \($0)" } ?? "")] \(n.headline)") }
        case .flag(let f, let outcome, let reason):
            obj["type"] = "reasoning_flag"; obj["line"] = f.line; obj["quote"] = f.quote; obj["issue"] = f.issue; obj["outcome"] = outcome
            if let reason { obj["reason"] = reason }
            flags.append((f, outcome, reason))
        case .map(let m, let upTo):
            obj["type"] = "map"; obj["line"] = upTo; obj["nodes"] = m.nodes.count
            obj["threads"] = m.nodes.filter { $0.type == .thread }.count
            obj["central_question"] = m.centralQuestion; obj["current"] = m.currentNodeId
        }
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) {
            events?.write(data + Data([0x0A]))
        }
    }

    func finish(session: Session, config: EngineConfig, wall: Double, talk: Double, mode: String,
                stages: [(name: String, seconds: Double)] = []) {
        try? events?.close()
        var md = "# Theseus run: \(session.meta.title)\n\n"
        md += "- Models: research `\(config.researchModel)`, cards `\(config.cardModel ?? config.researchModel)`, map and triage `\(config.mapModel)`; card search on the \(config.cheapSearch ? "map" : "card") model; map step in \(config.twoCallMap ? "two calls" : "one call"); proactivity \(session.meta.proactivity.rawValue), profile \(config.profile.name), mode \(mode)\n"
        if session.language != .english { md += "- Language: \(session.language.name)\n" }
        md += "- Talk replayed: \(CLI.fmtTime(talk)) in \(session.lines.count) lines; wall time \(CLI.fmtTime(wall))\n"
        if !stages.isEmpty { md += "- Time by step (they overlap): " + stages.map { "\($0.name) \(CLI.fmtTime($0.seconds))" }.joined(separator: "; ") + "\n" }
        let cost = session.estimatedCost
        md += String(format: "- **Estimated cost: $%.2f, about $%.2f per hour of talk**\n", cost, talk > 0 ? cost * 3600 / talk : 0)
        if let lat = session.summary.medianCardLatency {
            md += String(format: "- Card latency: median %.0f s from the oldest line the look hadn't read yet to the card%@\n", lat,
                         mode.contains("step") ? " (step mode: without the time the calls took)" : "")
        }
        for (model, u) in session.usageByModel.sorted(by: { $0.key < $1.key }) {
            md += String(format: "  - %@: $%.3f (%d input, %d cache read, %d cache write, %d output tokens, %d searches)\n",
                         model as NSString, u.cost, u.input, u.cacheRead, u.cacheWrite, u.output, u.searches)
        }
        md += steps(talk: talk)
        md += "\n## Cards (\(session.cards.count))\n\n"
        if session.cards.isEmpty { md += "_None._\n" }
        for c in session.cards {
            let line = cardLines[c.id].map { "L\($0)" } ?? "?"
            md += "- **\(line) · \(c.origin == .direct ? "asked" : "noticed") · \(c.kind.rawValue) · \(c.verdict.rawValue) · \(c.unsearched == true ? "no search" : c.confidence.rawValue)**: \(c.headline)\n"
            if let q = c.question { md += "  - Question: \(q)\n" }
            md += "  - About: \(c.about)\n  - \(c.detail)\n"
            for s in c.sources { md += "  - [\(s.title)](\(s.url))\(s.fromSearch ? "" : " ⚠️ not from a search")\n" }
        }
        let without = checks.filter { $0.outcome != .card }
        if !without.isEmpty {
            md += "\nLooked up without a card (\(without.count) of \(checks.count) checks):\n\n"
            for c in without {
                let why = c.dropped.isEmpty ? "" : ": " + c.dropped.map(\.rawValue).joined(separator: ", ")
                md += "- L\(c.line) \(c.claim) (\(c.outcome.rawValue)\(why))\n"
            }
        }
        if !session.claims.isEmpty {
            md += "\n## Claims left to check (\(session.claims.count))\n\n"
            for c in session.claims { md += "- L\(c.line) \(c.label) (\(c.text))\(c.earlier.map { ": checked before in \(Moment.name(title: $0.title, date: $0.date)), \($0.headline)" } ?? "")\n" }
        }
        md += "\n## Reasoning notes (\(session.notes.count))\n\n"
        if session.notes.isEmpty { md += "_None._\n" }
        for n in session.notes {
            md += "- **L\(n.line)\(n.speaker.map { " · " + session.displayName($0) } ?? "") · \(n.fallacy ?? n.kind.title)**: \(n.headline)\n"
            md += "  - “\(n.quote)”\n"
            if let q = n.otherQuote { md += "  - Earlier\(n.otherLine.map { ", L\($0)" } ?? ""): “\(q)”\n" }
            md += "  - \(n.detail)\n"
            md += "  - On the map: \(n.mapNodeId.flatMap { session.map.node(session.map.aliases?[$0] ?? $0)?.label } ?? "no node")\n"
        }
        if !flags.isEmpty {
            md += "\nFlags from the map step (\(flags.count)), what came of them and the reviewer's reason:\n\n"
            for (f, outcome, reason) in flags {
                md += "- L\(f.line) “\(f.quote)” (\(f.issue)): **\(outcome)**\(reason.map { ". " + $0 } ?? "")\n"
            }
        }
        md += "\n## Argument map (\(session.map.nodes.count) nodes, \(session.map.topics.count) topics, \(session.map.archive?.count ?? 0) folded by the merger)\n\n"
        md += "Central question: \(session.map.centralQuestion)\n\n"
        md += outline(session.map)
        if !session.map.path.isEmpty {
            md += "\nPath: " + session.map.path.compactMap { session.map.node($0)?.label }.joined(separator: " → ") + "\n"
        }
        md += "\n## Errors (\(errors.count))\n\n" + (errors.isEmpty ? "_None._\n" : errors.map { "- \($0)" }.joined(separator: "\n") + "\n")
        try? md.write(to: dir.appendingPathComponent("summary.md"), atomically: true, encoding: .utf8)
    }

    /// Time, tokens and cost of each step, what came of its calls, and why the rules dropped anything.
    private func steps(talk: Double) -> String {
        var order: [String] = []
        for c in calls where !order.contains(c.step) { order.append(c.step) }
        guard !order.isEmpty else { return "" }
        func counted(_ all: [String]) -> String {
            Dictionary(grouping: all, by: { $0 }).map { ($0.key, $0.value.count) }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }
                .map { "\($0.0) \($0.1)" }.joined(separator: ", ")
        }
        var table = "\n## Calls\n\n| Step | Calls | Failed | Median | Longest | Output tokens, median | Cost | An hour |\n|---|---|---|---|---|---|---|---|\n"
        var notes = ""
        for step in order {
            let cs = calls.filter { $0.step == step }
            let secs = cs.map(\.seconds).sorted(), tokens = cs.map(\.usage.output).sorted()
            let cost = cs.reduce(0) { $0 + $1.usage.cost }
            table += String(format: "| %@ | %d | %d | %.1f s | %.1f s | %d | $%.3f | $%.2f |\n", step as NSString, cs.count,
                            cs.filter { $0.errorType != nil }.count, secs[secs.count / 2], secs.last ?? 0, tokens[tokens.count / 2],
                            cost, talk > 0 ? cost * 3600 / talk : 0)
            // The map's outcomes are counts of edits: add them up instead.
            let outcomes = Set(cs.map(\.outcome)).count <= 6 ? counted(cs.map(\.outcome)) : ""
            let dropped = cs.flatMap(\.dropped)
            if !outcomes.isEmpty { notes += "- \(step): \(outcomes)\n" }
            if !dropped.isEmpty { notes += "- \(step), dropped by the rules: \(counted(dropped))\n" }
        }
        return table + "\n" + notes
    }

    private func outline(_ map: ArgumentMap) -> String {
        var children: [String: [MapNode]] = [:]
        for n in map.nodes { children[n.parent, default: []].append(n) }
        var out = ""
        func walk(_ n: MapNode, _ depth: Int) {
            var tags: [String] = [n.type.rawValue]
            if n.type == .thread && n.drift != .onTrack { tags.append(n.drift.rawValue) }
            if n.evidence != .none { tags.append("evidence: \(n.evidence.rawValue)") }
            if n.type != .root { tags.append(n.firstLine > 0 ? "L\(n.firstLine)" : "not discussed yet") }
            if let st = n.status { tags.append(st) }
            if n.id == map.currentNodeId { tags.append("NOW") }
            if n.id == map.activeTopic { tags.append("ACTIVE TOPIC") }
            out += String(repeating: "  ", count: depth) + "- \(n.label) _(\(tags.joined(separator: ", ")))_\n"
            if n.type == .thread && !n.summary.isEmpty { out += String(repeating: "  ", count: depth + 1) + "> \(n.summary)\n" }
            for c in children[n.id] ?? [] { walk(c, depth + 1) }
        }
        for r in map.nodes where r.type == .root { walk(r, 0) }
        return out.isEmpty ? "_Empty._\n" : out
    }
}
