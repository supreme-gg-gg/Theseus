import Combine
import Foundation

/// One discussion: transcript in, research cards and an argument map out.
/// Persisted under ~/Documents/Theseus Sessions/<id>/ so it survives pauses, quits and crashes.
@MainActor
final class Session: ObservableObject {
    @Published var meta: SessionMeta
    @Published private(set) var lines: [TranscriptLine] = []
    @Published private(set) var cards: [Card] = []
    /// Reasoning notes (Reasoning.swift): suggestions, kept apart from the checked cards.
    @Published private(set) var notes: [ReasoningNote] = []
    @Published private(set) var map = ArgumentMap()

    // Status, shown in the toolbar so a stalled assistant is obvious right away.
    @Published private(set) var researchState: WorkState = .idle
    @Published private(set) var answerState: WorkState = .idle
    @Published private(set) var mapState: WorkState = .idle
    @Published private(set) var lastOkAt: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var lastErrorAt: Date?
    @Published private(set) var usage = Usage()
    /// Usage per model id, for the cost estimate.
    @Published private(set) var usageByModel: [String: Usage] = [:]
    /// "Hey Theseus" said on its own: the next line is the question, if it comes before this time.
    @Published private(set) var askArmedUntil: Date?
    /// Ask is held down (⌃⌥Space on the Mac, the Ask button on the phone): everything said until it is let go
    /// is the question.
    @Published private(set) var askHeld = false
    @Published private(set) var pendingQuestions: [String] = []
    /// The claim being researched for an unprompted card, from triage, until the card lands or is dropped.
    /// The phone shows it as a placeholder so the stack reacts within seconds (never as a card: it isn't checked yet).
    @Published private(set) var checkingClaim: String?
    private var checkingLabel: String?
    /// Claims worth checking that Theseus left for you (Quiet, Balanced). None of them has been checked.
    @Published private(set) var claims: [ListedClaim] = []
    /// The ids of listed claims you asked to have checked, in order, until each gives a card or nothing.
    @Published private(set) var checkingListed: [String] = []

    let dir: URL
    let clock: SessionClock
    /// Every line, call, card and map change, for the CLI's events.jsonl.
    var onEvent: ((EngineEvent) -> Void)?
    private let fixedConfig: EngineConfig?
    private var config: EngineConfig { fixedConfig ?? .fromDefaults() }
    private var timer: Timer?
    private var researchInFlight = false
    private var mapInFlight = false
    private var lastResearchAt = Date.distantPast
    private var lastResearchLine = 0
    private var pendingHedge: String?
    private var lastMapAt = Date.distantPast
    private var lastMapLine = 0
    private var mapDirty = false
    private var backoffUntil = Date.distantPast
    /// Its own checks so far, kept with the session (checks.json) so a continued one still knows.
    private var checks = CheckHistory()
    /// Claims that were looked up and gave no card, so triage doesn't pick them again.
    var checkedNoCard: [String] { checks.noCard }
    private var cardCache = CacheKeepAlive()
    private var cacheRefreshInFlight = false
    private var recallInFlight = false

    // Tunables (the rest live in EngineProfile)
    var profile: EngineProfile { config.profile }
    private var mapMinInterval: TimeInterval { config.twoCallMap ? profile.whereInterval : profile.mapMinInterval }
    private var mapMinNewWords: Int { profile.mapMinNewWords }
    /// How long "Hey Theseus" on its own waits for someone to start the question.
    private let askWindow: TimeInterval = 10
    /// After Ask is let go, speech recognition gets this long to catch up with the last words before they are sent.
    nonisolated static let askReleaseTail: TimeInterval = 0.6
    /// When the line now being said began (the apps connect the microphone), so a long question isn't cut off by `askWindow`.
    var lineStartedAt: (() -> Date?)?
    /// The lines said while Ask is held, and whether it has been let go and is waiting for the tail.
    private var heldLines: [(text: String, line: Int)] = []
    private var askReleasing = false
    private var askGeneration = 0
    /// Tests: called with each question instead of researching it.
    var askOverride: ((String, Int?) -> Void)?
    /// Reasoning notes are at least this far apart. Flags raised in between wait, up to `flagLifetime`.
    private let noteCooldown: TimeInterval = 60
    private let flagLifetime: TimeInterval = 240
    /// A short chat that has run past its length falls back to the Mac's merger and global-pass cadence.
    private var isLongChat: Bool {
        guard let after = profile.longChatAfter else { return true }
        return Self.talkTime(lines) > after
    }
    /// The short-chat cost ceiling turns unprompted cards off; asking still works.
    /// It counts what was spent since the session was opened here, so a long Mac session can go on on the phone.
    var overCostCeiling: Bool { profile.costCeiling.map { estimatedCost - costWhenOpened >= $0 } ?? false }
    private var costWhenOpened = 0.0
    private var proactiveCardLifetime: Double { config.proactiveCardLifetime }
    /// CLI --no-map: research cards only.
    var disableMap = false
    /// The session is ending: the scheduler starts no new unprompted checks or map steps.
    private(set) var winding = false
    /// Opened from a past run: cards don't fade, so the run shows as it ended. Ends when a line is added.
    private(set) var isReview = false
    /// Cards that were dismissed when the session was opened for review (review shows them all).
    private var dismissedBeforeReview: Set<String> = []
    /// Made by `create()` in this process: an empty one is removed on close.
    private var createdHere = false
    /// Lines heard since this session was made or opened: a session only browsed needs no final pass.
    private(set) var linesAddedHere = 0
    /// Audio was recorded into it since it was opened (podcast mode).
    var recordedHere = false
    /// Listening is paused: the scheduler starts no unprompted checks or map steps, so nothing is spent.
    /// Asked questions are still answered.
    var paused = false
    private var writeFailureReported = false
    /// It was ended, or its folder was replaced by a copy from another device: this one must not save anything more.
    private(set) var abandoned = false
    /// Sessions open in this process, so a folder that is replaced can be let go of (`abandonOpen`).
    private static let openSessions = NSHashTable<Session>.weakObjects()
    /// Set when a saved session is opened: talk time before that, and the highest "Speaker n" it used.
    private(set) var continued: (at: Date, talkedBefore: TimeInterval)?
    private var speakerOffset = 0

    // "Hey Theseus" plus what speech recognition has made of it ("Hey sis" and "Hey, CCS" are from real sessions).
    // The mishearings are ordinary words or names, so they only count after "hey"; "hi" and "ok" need the exact name.
    nonisolated static let wake = try! NSRegularExpression(
        pattern: #"\b(?:hey[\s,.!]+(?:theseus|thesis|theses|theseas|thesus|theseous|the seus|these us|thesius|the sis|the zeus|sis|c\.? ?c\.? ?s|seuss|zeus|perseus)|(?:hi|okay|ok)[\s,]+theseus)\b[\s,.:!?-]*(.*)$"#,
        options: [.caseInsensitive])
    // A speaker signalling they're unsure: triggers an immediate check.
    nonisolated static let hedge = try! NSRegularExpression(
        pattern: #"(don'?t quote me|not (?:a hundred|100) percent sure|i'?m not (?:sure|certain)|if i remember (?:right|correctly)|correct me if i'?m wrong|i think it was|i forget (?:what|the)|something like \d|was it \d|i could be wrong)"#,
        options: [.caseInsensitive])

    /// The session library. `--library <folder>` points the app at another one (e.g. runs/ for testing).
    nonisolated(unsafe) static var libraryOverride: URL?
    nonisolated static var root: URL {
        if let o = libraryOverride { return o }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Theseus Sessions", isDirectory: true)
    }

    // MARK: Create / open / list

    /// - dir: where the session is stored (default: under `root`).
    /// - clock: the app uses real time; the CLI uses a manual or sped-up clock.
    /// - config: fixed settings (CLI); nil reads Settings on every call (app).
    /// - tickInterval: how often the scheduler runs on its own; nil means the caller calls `tick()`.
    init(meta: SessionMeta, dir: URL? = nil, clock: SessionClock = SystemClock(), config: EngineConfig? = nil,
         tickInterval: TimeInterval? = 2) {
        self.meta = meta
        self.dir = dir ?? Self.root.appendingPathComponent(meta.id, isDirectory: true)
        self.clock = clock
        self.fixedConfig = config
        self.lastTidyAt = meta.createdAt
        self.mapClockStart = meta.createdAt
        Self.openSessions.add(self)
        try? FileManager.default.createDirectory(at: self.dir, withIntermediateDirectories: true)
        if let tickInterval {
            timer = Timer.scheduledTimer(withTimeInterval: tickInterval, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in self?.tick() }
            }
        }
    }

    /// - language: what it will be held in; nil is English. It can still be changed until the first line (`setLanguage`).
    static func create(title: String = "", dir: URL? = nil, clock: SessionClock = SystemClock(), config: EngineConfig? = nil,
                       tickInterval: TimeInterval? = 2, language: SessionLanguage? = nil) -> Session {
        let id = newSessionId()
        let stamp = id.dropLast(5)
        let s = Session(meta: SessionMeta(id: id, title: title.isEmpty ? "Discussion \(stamp)" : title,
                                          createdAt: clock.now(), outline: "", proactivity: .balanced,
                                          language: language.flatMap { $0 == .english ? nil : $0.id }),
                        dir: dir, clock: clock, config: config, tickInterval: tickInterval)
        s.createdHere = true
        s.saveMeta()
        return s
    }

    /// "2026-12-19 20.15.00-ab12". The suffix keeps two sessions started in the same second apart; ids still sort by time.
    nonisolated static func newSessionId() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")   // 24-hour ids even where the phone uses a 12-hour clock
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return f.string(from: Date()) + "-" + UUID().uuidString.prefix(4).lowercased()
    }

    /// Open a session folder anywhere, e.g. a command-line run in runs/<name>/.
    /// `review`: keep every card as it was (no fading), for looking at a past run.
    /// The rest is as for `init` (tests).
    static func open(dir: URL, review: Bool = false, clock: SessionClock = SystemClock(), config: EngineConfig? = nil,
                     tickInterval: TimeInterval? = 2) -> Session? {
        guard let meta = Files.readJSON(dir.appendingPathComponent("meta.json"), as: SessionMeta.self) else { return nil }
        let s = Session(meta: meta, dir: dir, clock: clock, config: config, tickInterval: tickInterval)
        s.isReview = review
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let text = try? String(contentsOf: dir.appendingPathComponent("transcript.jsonl"), encoding: .utf8) {
            // A half-written last line after a crash is simply skipped.
            s.lines = text.split(separator: "\n").compactMap { try? decoder.decode(TranscriptLine.self, from: Data($0.utf8)) }
        }
        s.cards = s.loadSaved([Card].self, "cards.json") ?? []
        // Reviewing a past run: show every card it made, whether or not it had faded by the end.
        if review {
            s.dismissedBeforeReview = Set(s.cards.filter(\.dismissed).map(\.id))
            for i in s.cards.indices { s.cards[i].dismissed = false }
        }
        s.notes = s.loadSaved([ReasoningNote].self, "notes.json") ?? []   // dismissed notes stay dismissed: someone chose to
        s.claims = s.loadSaved([ListedClaim].self, "claims.json") ?? []
        s.map = s.loadSaved(ArgumentMap.self, "map.json") ?? ArgumentMap()
        s.checks = s.loadSaved(CheckHistory.self, "checks.json") ?? CheckHistory()
        s.topicLines = s.map.linesByTopic(count: s.lines.count)
        s.startMapClock(at: s.clock.now())
        s.usageByModel = s.loadSaved([String: Usage].self, "usage.json") ?? [:]
        s.usage = s.usageByModel.values.reduce(Usage(), +)
        s.costWhenOpened = s.estimatedCost
        s.continued = (s.clock.now(), talkTime(s.lines))
        s.speakerOffset = s.lines.compactMap { $0.speaker.flatMap(detectedSpeaker) }.max() ?? 0
        s.lastResearchLine = s.lines.count
        s.lastMapLine = s.lines.count
        s.pointsRead = Set(s.lines.map(\.n))
        s.declined = Set(s.map.unread ?? []).union(CallRecord.unmappedLines(in: dir, count: s.lines.count))
        s.cardsInPoints = Set(s.cards.map(\.id))
        return s
    }

    /// A saved file that exists but can't be read is set aside as `<name>.bad`, so the next save doesn't
    /// overwrite it, and reported in the status line.
    private func loadSaved<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        let url = dir.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        if let value = Files.readJSON(url, as: type) { return value }
        var bad = dir.appendingPathComponent(name + ".bad")
        if FileManager.default.fileExists(atPath: bad.path) {
            bad = dir.appendingPathComponent("\(name).\(Int(Date().timeIntervalSince1970)).bad")
        }
        try? FileManager.default.moveItem(at: url, to: bad)
        reportError("\(name) couldn't be read, so the session opened without it. The file was kept as \(bad.lastPathComponent).")
        return nil
    }

    /// Stops the scheduler and saves the session list entry. An empty session this process created is removed,
    /// unless it holds a recording.
    func close() {
        timer?.invalidate()
        timer = nil
        if abandoned { return }
        // Only if it heard something: a copy that was just looked at may be older than what is on disk by now.
        if !lines.isEmpty { if linesAddedHere > 0 { saveSummary() } }
        else if createdHere && !EpisodeAudio.exists(in: dir) { try? FileManager.default.removeItem(at: dir) }
    }

    /// Lets go of every open copy of the session in this folder: they start nothing and save nothing from now on.
    static func abandonOpen(at dir: URL, except keep: Session? = nil) {
        let path = SessionSummary.canonicalPath(dir)
        for s in openSessions.allObjects where s !== keep && SessionSummary.canonicalPath(s.dir) == path {
            s.abandoned = true
            s.winding = true
            s.timer?.invalidate()
            s.timer = nil
        }
    }

    /// Tells every open copy of the session in this folder which project it is in now (`Project.put` has saved it).
    static func setProject(_ project: String?, at dir: URL) {
        let path = SessionSummary.canonicalPath(dir)
        for s in openSessions.allObjects where s.meta.project != project && SessionSummary.canonicalPath(s.dir) == path {
            s.meta.project = project
        }
    }

    /// Adds a call made for a saved session after it ended to what it cost. It may be open again.
    static func add(_ u: Usage, model: String, at dir: URL) {
        let path = SessionSummary.canonicalPath(dir)
        if let open = openSessions.allObjects.first(where: { !$0.abandoned && SessionSummary.canonicalPath($0.dir) == path }) { return open.record(u, model: model) }
        var all = Files.readJSON(dir.appendingPathComponent("usage.json"), as: [String: Usage].self) ?? [:]
        all[model] = (all[model] ?? Usage()) + u
        Files.writeJSON(all, to: dir.appendingPathComponent("usage.json"))
        guard var s = SessionSummary.load(dir: dir) else { return }
        s.costUSD = (all.values.reduce(0) { $0 + $1.cost } * 1000).rounded() / 1000
        Files.writeJSON(s, to: dir.appendingPathComponent("summary.json"))
    }

    /// Seconds of conversation: a break of more than 5 minutes between lines (the session was stopped and
    /// continued later, maybe on another device) doesn't count.
    nonisolated static func talkTime(_ lines: [TranscriptLine]) -> TimeInterval {
        zip(lines, lines.dropFirst()).reduce(0) { total, pair in
            let gap = pair.1.at.timeIntervalSince(pair.0.at)
            return gap > 0 && gap <= longestPause ? total + gap : total
        }
    }
    nonisolated static let longestPause: TimeInterval = 300

    /// 2 for "Speaker 2", the label speaker detection gives; nil for a name.
    nonisolated static func detectedSpeaker(_ label: String) -> Int? {
        label.hasPrefix("Speaker ") ? Int(label.dropFirst("Speaker ".count)) : nil
    }

    /// A reviewed past session gets a new line: it is live again, so cards fade as usual.
    private func continueLive() {
        isReview = false
        for i in cards.indices where dismissedBeforeReview.contains(cards[i].id) { cards[i].dismissed = true }
        dismissedBeforeReview = []
    }

    // MARK: Inputs

    func setOutline(_ text: String) {
        meta.outline = text
        saveMeta()
        mapDirty = true
    }

    func setProactivity(_ p: Proactivity) {
        meta.proactivity = p
        saveMeta()
    }

    /// The language the session is held in: it sets the recognizer and what the models write in.
    var language: SessionLanguage { SessionLanguage.saved(meta.language) }

    /// One language per session, chosen before it starts: once something was said, it stays. A recording's is chosen
    /// in the import sheet.
    var canChangeLanguage: Bool { lines.isEmpty && meta.importedFrom == nil }

    func setLanguage(_ l: SessionLanguage) {
        guard canChangeLanguage, l != language else { return }
        meta.language = l == .english ? nil : l.id   // English sessions are saved as they always were
        saveMeta()
    }

    /// The default in Settings changed: a session that hasn't started follows it, unless it was given a language of its own.
    func defaultLanguageChanged(from old: SessionLanguage, to new: SessionLanguage) {
        if language == old { setLanguage(new) }
    }

    /// "Hey Theseus" on its own: the next line is the question, if it is begun within `askWindow`.
    private func armQuestion() {
        askArmedUntil = clock.now().addingTimeInterval(askWindow)
    }

    /// Ask pressed (⌃⌥Space held down, or the phone's Ask button): everything said from now until `endAsk` is the
    /// question. `flush` commits the line already in progress first, as an ordinary line, so it can't become part
    /// of the question. Pressing again while the release is still waiting for its last words carries on the same question.
    func beginAsk(flush: () -> Void) {
        if askHeld {
            if askReleasing { askReleasing = false; askGeneration += 1 }
            return   // key repeat, or pressed again before the last release was sent
        }
        askArmedUntil = nil   // a waiting "Hey Theseus" mustn't take the flushed line as its question
        flush()
        askHeld = true
        heldLines = []
    }

    /// Ask let go: wait `tail` seconds for speech recognition to catch up with the last words, commit them with
    /// `flush`, and send everything said while held as one question. Then it's back to listening as usual:
    /// nothing said after this is part of the question. Returns whether a question was sent (false when nothing
    /// was heard while held, or Ask was pressed again meanwhile).
    @discardableResult
    func endAsk(tail: TimeInterval = Session.askReleaseTail, flush: () -> Void) async -> Bool {
        guard askHeld, !askReleasing else { return false }
        askReleasing = true
        let generation = askGeneration
        if tail > 0 { try? await Task.sleep(for: .seconds(tail)) }
        guard askHeld, askReleasing, generation == askGeneration else { return false }
        flush()
        askHeld = false
        askReleasing = false
        let parts = heldLines
        heldLines = []
        let question = Words.join(parts.map(\.text)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return false }
        ask(question, line: parts.first?.line)
        return true
    }

    /// A finished utterance from speech recognition, a replay, or typing.
    /// `startedAt`: when its first words were heard, if known.
    /// `forceAsk`: the whole text is a question for Theseus (typed into the Ask box).
    func addUtterance(_ raw: String, source: LineSource, speaker: String? = nil, startedAt: Date? = nil, forceAsk: Bool = false) {
        let text = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !text.isEmpty else { return }

        var question: String?
        var isAsk = false
        var heldPart: String?
        let range = NSRange(text.startIndex..., in: text)
        // The wake phrase and the phrases of doubt are English lists: other languages do without (`SessionLanguage`).
        let language = language
        let wakeRest = !language.wakePhrase ? nil : Self.wake.firstMatch(in: text, range: range).flatMap { Range($0.range(at: 1), in: text) }
            .map { String(text[$0]).trimmingCharacters(in: .whitespacesAndNewlines) }
        if forceAsk {
            question = text
            isAsk = true
        } else if askHeld {
            // Ask is held: part of the question, sent when it is let go. "Hey Theseus" in it isn't needed.
            isAsk = true
            heldPart = wakeRest ?? text
        } else if let rest = wakeRest {
            isAsk = true
            if rest.wordCount >= 3 {
                question = rest
                askArmedUntil = nil
            } else {
                armQuestion()   // "Hey Theseus" … pause … question
            }
        } else if let until = askArmedUntil, startedAt ?? clock.now() < until {
            question = text
            isAsk = true
            askArmedUntil = nil
        }

        if isReview { continueLive() }
        if continued != nil, linesAddedHere == 0 { startMapClock(at: clock.now()) }
        // Speaker detection starts again from Speaker 1 when a saved session is continued, and that may be someone
        // else now: number on, so nobody's words go under the name given to another voice earlier.
        var speaker = speaker
        if source == .mic, speakerOffset > 0, let n = speaker.flatMap(Self.detectedSpeaker) { speaker = "Speaker \(n + speakerOffset)" }
        let line = TranscriptLine(n: lines.count + 1, at: clock.now(), text: text, source: source, ask: isAsk, speaker: speaker)
        lines.append(line)
        linesAddedHere += 1
        saved(Files.appendLine(line, to: dir.appendingPathComponent("transcript.jsonl")), "the transcript")
        onEvent?(.line(line))

        if let heldPart, !heldPart.isEmpty {
            heldLines.append((heldPart, line.n))
        } else if let question {
            ask(question, line: line.n)
        } else if !isAsk, language.doubtPhrases, Self.hedge.firstMatch(in: text, range: range) != nil {
            pendingHedge = text
        }
    }

    // MARK: Scheduler

    /// True while any model call is running or queued.
    var isBusy: Bool { researchInFlight || mapInFlight || reasoningInFlight || cacheRefreshInFlight || recallInFlight
        || !pendingQuestions.isEmpty || !checkingListed.isEmpty }

    /// Run the scheduler once: expire cards, then start a proactive check or a map refresh if due.
    func tick() {
        let now = clock.now()
        if !isReview && !profile.cardsStay { expireOldCards(now) }
        if let until = askArmedUntil, now >= until, lineStartedAt?() ?? now >= until { askArmedUntil = nil }
        guard now >= backoffUntil, !winding, !paused else { return }

        if let pacing = meta.proactivity.pacing, !researchInFlight, !overCostCeiling {
            let newWords = wordsSince(lastResearchLine)
            let hedgeReady = pendingHedge != nil && now.timeIntervalSince(lastResearchAt) > 10
            if hedgeReady || (newWords >= pacing.minWords && now.timeIntervalSince(lastResearchAt) >= pacing.cooldown) {
                researchInFlight = true
                Task { await self.proactive() }
            } else if !cacheRefreshInFlight, lines.count >= Self.stableBlockLines, cardCache.isDue(at: now) {
                cacheRefreshInFlight = true
                Task { await self.refreshCardCache() }
            }
        }

        if !disableMap, !mapInFlight, now.timeIntervalSince(lastMapAt) >= mapMinInterval {
            if wordsSince(lastMapLine) >= mapMinNewWords || (mapDirty && !lines.isEmpty) || pointsDue() {
                mapInFlight = true
                Task { await self.updateMap() }
            }
        }
        checkReasoningIfDue()
    }

    private func wordsSince(_ index: Int) -> Int {
        guard index < lines.count else { return 0 }
        return lines[index...].filter { !$0.ask }.reduce(0) { $0 + $1.text.wordCount }
    }

    private func expireOldCards(_ now: Date) {
        var changed = false
        // The two newest cards never fade on their own, so fast talk doesn't leave one card on screen.
        let newest = Set(cards.filter { !$0.dismissed }.sorted { $0.createdAt > $1.createdAt }.prefix(2).map(\.id))
        for i in cards.indices where cards[i].origin == .proactive && !cards[i].pinned && !cards[i].dismissed
            && !newest.contains(cards[i].id) {
            if now.timeIntervalSince(cards[i].createdAt) > proactiveCardLifetime {
                cards[i].dismissed = true
                changed = true
            }
        }
        if changed { saveCards() }
        // Notes leave the column the same way (the newest stays); their map badge stays until dismissed.
        let newestNote = notes.last { !$0.dismissed }?.id
        var notesChanged = false
        for i in notes.indices where !notes[i].dismissed && !notes[i].faded && notes[i].id != newestNote
            && now.timeIntervalSince(notes[i].createdAt) > proactiveCardLifetime {
            notes[i].faded = true
            notesChanged = true
        }
        if notesChanged { saveNotes() }
    }

    /// Bring the map up to date with every line so far (the CLI calls this at the end of a replay).
    func flushMap() async {
        guard !lines.isEmpty, lastMapLine < lines.count || mapDirty || pointsDue(ending: true) || !unfinishedTopics().isEmpty else { return }
        while mapInFlight { try? await Task.sleep(nanoseconds: 100_000_000) }
        mapInFlight = true
        await updateMap(ending: true)
    }

    /// The session is ending: start no more unprompted checks or map steps. Calls already running finish,
    /// and asked questions are still answered.
    func stopStartingWork() { winding = true }

    /// How long the end of a session waits for a check still running, and for a question someone is waiting on.
    nonisolated static let endWaitForChecks: TimeInterval = 20, endWaitForAnswers: TimeInterval = 90

    /// Ends the session: running calls land, the map gets its final pass, and everything is saved. After this it saves
    /// nothing more, so a call that still comes in late can't write over the copy opened for the recap. What it didn't
    /// wait for isn't lost: a question leaves a card saying so, and a claim being checked goes on the list.
    func finish(waitForChecks: TimeInterval = endWaitForChecks, waitForAnswers: TimeInterval = endWaitForAnswers) async {
        stopStartingWork()
        let started = Date()
        while isBusy, Date().timeIntervalSince(started) < (pendingQuestions.isEmpty ? waitForChecks : waitForAnswers) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if linesAddedHere > 0 { await finishMap() }   // opened but nothing said: nothing to pay for
        if !abandoned {
            askQueue = []
            for q in pendingQuestions { add(Self.noAnswerCard(question: q, finished: false, searched: false, at: clock.now())) }
            pendingQuestions = []
            if let checkingClaim, meta.proactivity.listsClaims {
                list(checkingClaim, label: checkingLabel, important: false, atLine: lines.count)
            }
        }
        close()
        abandoned = true
    }

    /// End of a session: bring the map up to date and run the final global pass, so the recap reads
    /// regrouped topics and a central question even when the session was too short for a periodic one.
    func finishMap() async {
        guard !disableMap else { return }
        await flushMap()
        await tidyLastTopics()
        // Flags still waiting (or raised by that last step) are reviewed now, so the recap has them.
        let held = Task { await self.checkHeldFlags() }
        await finalTidy()
        await held.value
        // What isn't on the map can't be found from another session, and has to be said there.
        var unread = declined
        if lastMapLine < lines.count { unread.formUnion((lastMapLine + 1)...lines.count) }
        if config.twoCallMap { unread.formUnion(lines.map(\.n).filter { !pointsRead.contains($0) }) }
        map.unread = unread.sorted()
        saveMap()
    }

    /// Without a periodic merge (short chats) a topic is only tidied when the talk leaves it, so the one it ended on
    /// would keep every point it ever got.
    private func tidyLastTopics() async {
        guard !profile.periodicMerge else { return }
        while mapInFlight { try? await Task.sleep(nanoseconds: 100_000_000) }
        mapInFlight = true
        defer { mapInFlight = false }
        let earlier = lines.count - linesAddedHere
        for t in map.topics.map(\.id) where t != ArgumentMap.earlierTopicsId && map.lastActivity(t) > earlier
            && map.subtree(t).count != nodesAtLastMerge[t] {
            do { try await mergeTopic(t) } catch { failed(error) { mapState = .error } }
        }
    }

    private func finalTidy() async {
        guard profile.tidyAtEnd, lines.count >= 12, map.topics.count > 0 else { return }
        while mapInFlight { try? await Task.sleep(nanoseconds: 100_000_000) }
        mapInFlight = true
        defer { mapInFlight = false }
        do { try await tidyMap() } catch { failed(error) { mapState = .error } }
    }

    // MARK: Model calls

    /// Older lines go to the model in blocks of this many, each cached once full (`ClaudeClient.blocks`).
    static let stableBlockLines = 40

    /// The whole transcript plus the task, with the older lines in fixed blocks so they can be cached.
    private func promptInput(_ intro: String, task: String) -> PromptInput {
        if lines.isEmpty { return PromptInput(intro: intro, recentLines: "(nothing said yet)", task: task) }
        let n = Self.stableBlockLines
        let cut = (lines.count / n) * n
        let fmt: (ArraySlice<TranscriptLine>) -> String = { slice in slice.map { self.format($0) }.joined(separator: "\n") }
        return PromptInput(intro: intro, stableBlocks: stride(from: 0, to: cut, by: n).map { fmt(lines[$0..<($0 + n)]) },
                           recentLines: cut < lines.count ? fmt(lines[cut...]) : "", task: task)
    }

    /// Only the latest part of the transcript, uncached, for the live map step: cost per call stays flat however
    /// long the talk runs. Lines before `markFrom` are labelled as context already handled.
    /// (Unprompted research on a recent window was tried on the phone, Dec 18: same cost, since search results
    /// are most of a research call, and one wrong card in 25 against none with the whole transcript.)
    private func windowInput(_ intro: String, task: String, words: Int, markFrom: Int? = nil) -> PromptInput {
        if lines.isEmpty { return PromptInput(intro: intro, recentLines: "(nothing said yet)", task: task, cache: false) }
        var start = lines.count
        var count = 0
        while start > 0 && count < words { start -= 1; count += lines[start].text.wordCount }
        if let m = markFrom { start = min(start, max(0, m - 12)) }   // always include the new lines plus a little context
        let text = lines[start...].map { l -> String in
            let f = format(l)
            if let m = markFrom, l.n <= m { return f + " (context)" }
            return f
        }.joined(separator: "\n")
        let note = start > 0 ? "(earlier lines omitted)\n" : ""
        return PromptInput(intro: intro, recentLines: note + text, task: task, cache: false)
    }

    /// Makes a model call, times it and counts its cost. Every call ends in one `log`: a failed one here, any other
    /// by the caller, once it knows what came of the reply.
    private func timed<T>(_ step: String, _ client: ClaudeClient, line: Int? = nil,
                          _ body: (ClaudeClient) async throws -> (T, Usage, String)) async throws -> (T, CallRecord) {
        var call = CallRecord(step: step, line: line ?? lines.count, startedAt: clock.now(), requestModel: client.model)
        let started = Date()
        onEvent?(.callStarted(kind: step, atLine: call.line))
        func answered(_ u: Usage, by model: String) {
            call.usage = u
            call.responseModel = model
            record(u, model: model)
        }
        do {
            let (reply, u, model) = try await body(client)
            call.seconds = Date().timeIntervalSince(started)
            answered(u, by: model)
            return (reply, call)
        } catch {
            call.seconds = Date().timeIntervalSince(started)
            guard var e = error as? LLMError else { log(call, "failed", error: error); throw error }
            // A refused or cut-off reply was still billed: count it.
            if let u = e.usage, let m = e.model { answered(u, by: m) }
            if e.kind == .cutOff { e.message = "The \(step) reply was cut off (max_tokens); it will try again." }
            log(call, "failed", error: e)
            throw e
        }
    }

    /// Writes the call to `calls.jsonl`, with what came of it and why the rules dropped anything from the reply.
    private func log(_ call: CallRecord, _ outcome: String, dropped: [String] = [], error: Error? = nil) {
        var call = call
        call.outcome = outcome
        call.dropped = dropped
        if let error {
            call.errorType = (error as? LLMError)?.kind.rawValue ?? "_OTHER"
            call.errorMessage = error.localizedDescription
        }
        saved(Files.appendLine(call, to: dir.appendingPathComponent("calls.jsonl")), "the call log")
        onEvent?(.callFinished(call))
    }

    /// A reply that isn't the JSON it should be.
    private func invalid(_ call: CallRecord, _ message: String) -> LLMError {
        let e = LLMError(kind: .format, message: message)
        log(call, "failed", error: e)
        return e
    }

    private func format(_ l: TranscriptLine) -> String {
        let secs = max(0, Int(l.at.timeIntervalSince(meta.createdAt)))
        let ts = String(format: "%d:%02d:%02d", secs / 3600, (secs % 3600) / 60, secs % 60)
        let who = l.speaker.map { " \(displayName($0)):" } ?? ""
        return "L\(l.n) [\(ts)]\(l.ask ? " (asked Theseus)" : "")\(who) \(l.text)"
    }

    /// The name sent to the model for a detected speaker, and written in run reports.
    func displayName(_ speaker: String) -> String { meta.speakerNames?[speaker] ?? speaker }

    /// The name the apps show: the same, with an unnamed "Speaker 2" in the session's language.
    func shownName(_ speaker: String) -> String { language.speakerName(speaker, names: meta.speakerNames) }

    /// Names a detected speaker everywhere: past lines, prompts from now on, the transcript panel.
    func nameSpeaker(_ speaker: String, as name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var names = meta.speakerNames ?? [:]
        names[speaker] = n.isEmpty ? nil : n
        meta.speakerNames = names
        saveMeta()
        objectWillChange.send()
    }

    /// The day this is being said, for the prompts: a session continued on another day is about that day. An imported
    /// recording stays on the day it was recorded, also when one of its claims is checked later.
    var talkDate: Date { meta.importedFrom == nil ? continued?.at ?? meta.createdAt : meta.createdAt }

    /// A system prompt, with the line that names the session's language when it isn't the prompts' own.
    /// `notes`: the prompt asks for reasoning flags or notes.
    private func inLanguage(_ system: String, notes: Bool = false) -> String { Prompts.inLanguage(system, language, notes: notes) }

    private static let transcriptIntro = "Full transcript of the discussion so far:"
    /// Unprompted cards use this effort. The cache refresh has to match it.
    private static let cardEffort = Effort.low

    /// Keeps the transcript in the card model's prompt cache while no card is being checked (a quiet stretch,
    /// or the card budget is used up), so the next check doesn't pay to load it again.
    private func refreshCardCache() async {
        defer { cacheRefreshInFlight = false }
        let cfg = config, at = clock.now()
        do {
            let (_, call) = try await timed("refresh", cfg.cards()) {
                let (u, model) = try await $0.refreshCache(system: inLanguage(Prompts.researchSystem(outline: meta.outline, date: talkDate)),
                                                           input: promptInput(Self.transcriptIntro, task: "(no task)"),
                                                           maxSearches: cfg.profile.proactiveSearches, effort: Self.cardEffort)
                return ((), u, model)
            }
            log(call, "refreshed")
            cardCache.refreshed(at: at)
        } catch {
            cardCache.lost()   // it only saves money: nothing to tell the user
            NSLog("[Theseus] The cache refresh failed: %@", error.localizedDescription)
        }
    }

    /// Notes what came of a check, and remembers a claim that was looked up properly but gave no card.
    private func checked(_ claim: String, _ outcome: CheckOutcome, dropped: [CardDrop] = [], evidence: [Evidence.Passage], atLine: Int) {
        if outcome == .noCard || outcome == .dropped || outcome == .refused {
            checks.noCard = Array((checks.noCard + [claim]).suffix(CheckHistory.maxNoCard))
            saveChecks()
        }
        onEvent?(.checked(claim: claim, outcome: outcome, dropped: dropped, evidence: evidence, atLine: atLine))
    }

    /// The cheap model's search for a claim. Empty when it is off, failed or found nothing: the card model then searches.
    private func evidence(for claim: String, _ cfg: EngineConfig) async -> Evidence {
        guard cfg.cheapSearch else { return Evidence() }
        do {
            let (e, call) = try await timed("search", cfg.map()) {
                let e = try await $0.gatherEvidence(claim: claim, maxSearches: cfg.profile.proactiveSearches)
                return (e, e.usage, e.model)
            }
            log(call, e.passages.isEmpty ? "nothing found" : "passages")
            return e
        } catch {
            NSLog("[Theseus] The cheap search failed, so the card model searches: %@", error.localizedDescription)
            return Evidence()
        }
    }

    private func proactive() async {
        defer { researchInFlight = false }
        let level = meta.proactivity
        guard level != .off else { return }
        let now = clock.now()
        lastResearchAt = now
        // Eager's card budget: no more unprompted cards in this 10-minute window, so don't spend on looking. The new
        // lines stay unread until the budget allows a check. The other levels go on looking, and list what they find.
        if level == .eager {
            let recent = cards.filter { $0.origin == .proactive && now.timeIntervalSince($0.createdAt) < 600 }.count
            guard recent < Proactivity.eagerCardsPer10Min else { pendingHedge = nil; return }
        }
        let hedge = pendingHedge
        pendingHedge = nil
        // Only the last ~2 minutes are worth checking: after a long wait, older claims are stale.
        let fresh = lines.firstIndex { now.timeIntervalSince($0.at) <= 120 } ?? lines.count
        let from = max(lastResearchLine, fresh)
        lastResearchLine = lines.count
        // The wait for a card counts from the first of these lines: any of them may hold the claim.
        let heardAt = (from < lines.count ? lines[from] : lines.last)?.at ?? now
        let heardLine = lines.count

        let newLines = lines.count > from ? lines[from...].map { format($0) }.joined(separator: "\n") : "(nothing new)"
        let cfg = config
        let memory = level == .quiet ? nil : earlierSessions   // on Quiet nothing of an earlier session shows unasked
        /// The claim being checked and how it was picked, until the check has an answer.
        var picked: (claim: String, label: String?, important: Bool)?
        do {
            // 1. Triage on the cheap model: is anything here worth a web search?
            let (data, call) = try await timed("triage", cfg.map()) {
                try await $0.structured(
                    system: inLanguage(Prompts.triageSystem(outline: meta.outline, listing: level.listsClaims, earlier: memory != nil, date: talkDate)),
                    input: promptInput(Self.transcriptIntro,
                                       task: Prompts.triageTask(newLines: newLines, cards: ownCards, checkedNoCard: checkedNoCard,
                                                                listed: level.listsClaims ? claims.suffix(Self.maxListedInPrompt).map(\.text) : [],
                                                                map: map, hedge: hedge)),
                    schema: Prompts.triageSchema(listing: level.listsClaims, earlier: memory != nil), effort: .low, maxTokens: ReplyLimit.triage)
            }
            let triage = try? JSONDecoder().decode(TriageDTO.self, from: data)
            checks.own.removeAll { now.timeIntervalSince($0) >= 600 }
            if let memory, let meant = triage?.earlier?.trimmingCharacters(in: .whitespacesAndNewlines), !meant.isEmpty {
                remind(of: meant, said: newLines, from: memory, heardAt: heardAt, heardLine: heardLine)
            }
            guard let t = triage, t.check == true,
                  let claim = t.claim?.trimmingCharacters(in: .whitespacesAndNewlines), !claim.isEmpty else {
                log(call, "nothing to check")
                succeeded { researchState = .idle }
                return
            }
            // Settled in an earlier session of the project: that card is offered instead. On Quiet nothing of one shows unasked.
            if level != .quiet, let earlier = await earlierCheck(of: claim, label: t.label) {
                list(claim, label: t.label, important: t.priority == "high", atLine: heardLine, earlier: earlier)
                log(call, "checked in an earlier session")
                succeeded { researchState = .idle }
                return
            }
            // 2. Check it now, or list it for a tap: that's where the levels differ.
            guard level.checksNow(important: t.priority == "high", recentChecks: checks.own.count) else {
                let added = list(claim, label: t.label, important: t.priority == "high", atLine: heardLine)
                log(call, added ? "listed" : "listed before")
                succeeded { researchState = .idle }
                return
            }
            log(call, "to check")
            checks.own.append(now)
            saveChecks()
            picked = (claim, t.label, t.priority == "high")
            // Only now is something being researched: triage alone is part of listening, and mostly finds nothing.
            researchState = .working
            checkingClaim = claim
            checkingLabel = t.label
            defer { checkingClaim = nil }
            let outcome = try await check(claim, heardAt: heardAt, heardLine: heardLine, cfg)
            // It never got an answer: leave it for a tap.
            if level.listsClaims, outcome == .unfinished {
                list(claim, label: t.label, important: t.priority == "high", atLine: heardLine)
            }
            succeeded { researchState = .idle }
        } catch {
            // Nothing came of a failed call, so nothing may be lost to it. A check doesn't count against the limit, and
            // its claim is listed for a tap. Otherwise the next look reads these lines again, while they are fresh
            // (unless Claude declined them: it would again).
            if picked != nil, let i = checks.own.lastIndex(of: now) { checks.own.remove(at: i); saveChecks() }
            if let picked, level.listsClaims {
                list(picked.claim, label: picked.label, important: picked.important, atLine: heardLine)
            } else if (error as? LLMError)?.kind != .refusal, lastResearchLine == heardLine {
                lastResearchLine = from
                if pendingHedge == nil, let hedge, lines[from..<heardLine].contains(where: { $0.text == hedge }) { pendingHedge = hedge }
            }
            failed(error) { researchState = .error }
        }
    }

    /// Researches one claim on the card model, with web search, and adds the card if it passes the accuracy rules.
    /// The same for a claim Theseus picked and one you tapped. `heardAt`: when the wait for the card began.
    /// `listed`: it was picked at `heardLine`, maybe long ago, rather than from what was just said.
    private func check(_ claim: String, heardAt: Date, heardLine: Int, listed: Bool = false, _ cfg: EngineConfig) async throws -> CheckOutcome {
        let found = await evidence(for: claim, cfg)
        cardCache.used(at: clock.now())
        var res: ResearchResult
        let call: CallRecord
        do {
            (res, call) = try await timed("proactive", cfg.cards()) {
                let r = try await $0.research(
                    system: inLanguage(Prompts.researchSystem(outline: meta.outline, date: talkDate)),
                    input: promptInput(Self.transcriptIntro,
                                       task: Prompts.proactiveTask(claim: claim, fromLine: listed ? heardLine : nil, cards: ownCards, map: map,
                                                                   evidence: found.passages)),
                    maxSearches: cfg.profile.proactiveSearches, effort: Self.cardEffort,
                    maxTokens: ClaudeClient.checkMaxTokens,   // capped: each search adds a round of results to the input; keeps Balanced under $2/hour
                    fallback: false)   // only the card model's own judgement becomes a card
                return (r, r.usage, r.model)
            }
        } catch let e as LLMError where e.kind == .refusal {
            checked(claim, .refused, evidence: found.passages, atLine: heardLine)   // asking again would be declined again
            return .refused
        }
        // Only pages it was shown a passage from, besides its own results: it can't cite one it never read.
        for p in found.passages { res.searchedURLs[HTTP.normalizeURL(p.url)] = p.title }
        // The triage's map_node_id is a guess about the claim, not the card: only the card's own id badges the map.
        let (made, dropped) = Self.cards(from: res, origin: .proactive, question: nil, at: clock.now())
        for var card in made.prefix(1) {
            card.latency = clock.now().timeIntervalSince(heardAt)
            card.line = heardLine
            add(card)
        }
        let outcome: CheckOutcome = !made.isEmpty ? .card : !dropped.isEmpty ? .dropped : res.finished ? .noCard : .unfinished
        log(call, outcome.rawValue, dropped: dropped.map(\.rawValue))
        checked(claim, outcome, dropped: dropped, evidence: found.passages, atLine: heardLine)
        return outcome
    }

    // MARK: Listed claims

    /// Triage is told about this many of the latest listed claims, so it doesn't pick them again.
    private static let maxListedInPrompt = 20
    /// At most this many tapped claims are checked at once; later ones wait their turn.
    static let maxListedInFlight = 2
    private var listedRunning = 0
    /// Tests: what checking a listed claim comes to, instead of researching it.
    var checkOverride: ((String) async -> CheckOutcome)?

    /// False when it is on the list already, or a card answered it.
    @discardableResult
    func list(_ claim: String, label: String? = nil, important: Bool, atLine line: Int, earlier: EarlierCheck? = nil) -> Bool {
        let short = (label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // A card that found nothing (a question that failed, say) answered nothing.
        let known = claims.map(\.label) + cards.filter { !$0.sources.isEmpty }.map(\.about)
        guard !known.contains(where: { ListedClaim.repeats(short.isEmpty ? claim : short, $0) }) else { return false }
        let listed = ListedClaim(label: short.isEmpty ? claim : short, text: claim, line: line, at: clock.now(), earlier: earlier)
        claims.append(listed)
        saveClaims()
        onEvent?(.listed(listed, important: important, atLine: line))
        return true
    }

    /// You asked for a listed claim to be checked. It leaves the list when a card comes of it.
    func checkListed(_ id: String) {
        guard claims.contains(where: { $0.id == id && !$0.noAnswer }), !checkingListed.contains(id) else { return }
        checkingListed.append(id)
        if listedRunning < Self.maxListedInFlight { runListed(id) }
    }

    func removeListed(_ id: String) {
        guard !checkingListed.contains(id) else { return }
        claims.removeAll { $0.id == id }
        saveClaims()
    }

    private func runListed(_ id: String) {
        guard let claim = claims.first(where: { $0.id == id }) else { return }
        listedRunning += 1
        Task {
            do {
                let outcome: CheckOutcome
                if let checkOverride { outcome = await checkOverride(claim.text) } else {
                    outcome = try await check(claim.text, heardAt: clock.now(), heardLine: claim.line, listed: true, config)
                }
                switch outcome {
                case .card: claims.removeAll { $0.id == id }
                case .noCard, .dropped, .refused: if let i = claims.firstIndex(where: { $0.id == id }) { claims[i].noAnswer = true }
                // It never got an answer, so it can be tapped again.
                case .unfinished: reportError("That check didn't finish. Try it again.")
                }
                saveClaims()
            } catch {
                failed(error) {}
            }
            listedRunning -= 1
            checkingListed.removeAll { $0 == id }
            startNextListed()
        }
    }

    /// The first `listedRunning` ids are running; the next one waits.
    private func startNextListed() {
        if !abandoned, listedRunning < Self.maxListedInFlight, checkingListed.count > listedRunning { runListed(checkingListed[listedRunning]) }
    }

    /// At most this many questions are researched at once; later ones wait their turn.
    static let maxAsksInFlight = 2
    private var asksRunning = 0
    private var askQueue: [(question: String, line: Int?, askedAt: Date)] = []

    /// A direct question (typed, hotkey, or "Hey Theseus …"). Runs alongside proactive work.
    /// `line`: the transcript line it was asked on.
    func ask(_ question: String, line: Int? = nil) {
        if let askOverride { askOverride(question, line); return }
        pendingQuestions.append(question)
        answerState = .working
        let item = (question: question, line: line, askedAt: clock.now())
        if asksRunning < Self.maxAsksInFlight { answer(item) } else { askQueue.append(item) }
    }

    private func answer(_ item: (question: String, line: Int?, askedAt: Date)) {
        asksRunning += 1
        Task {
            defer {
                asksRunning -= 1
                if let i = pendingQuestions.firstIndex(of: item.question) { pendingQuestions.remove(at: i) }
                if !askQueue.isEmpty { answer(askQueue.removeFirst()) }
            }
            do {
                let recall = await lookUp(item.question)
                if let recall, recall.passages.isEmpty, recall.aboutEarlier, let project = Project.find(meta.project) {
                    var card = project.notFound(question: item.question, about: item.question, recall: recall, at: clock.now())
                    card.latency = clock.now().timeIntervalSince(item.askedAt)
                    card.line = item.line
                    add(card)
                    succeeded { answerState = pendingQuestions.count > 1 ? .working : .idle }
                    return
                }
                let opened = recall.flatMap { $0.passages.isEmpty ? nil : $0 }
                let task = Prompts.directTask(question: item.question, cards: cards, map: map,
                                              earlier: opened.map(Prompts.earlierForQuestion) ?? "")
                let (res, call) = try await timed("ask", config.research()) {
                    let r = try await $0.research(
                        system: inLanguage(Prompts.researchSystem(outline: meta.outline, date: talkDate)),
                        input: promptInput("Full transcript of the discussion so far:", task: task),
                        maxSearches: config.profile.askSearches, effort: .medium, fallback: true)
                    return (r, r.usage, r.model)
                }
                var made = Self.cards(from: res, origin: .direct, question: item.question, recall: opened, at: clock.now()).cards.prefix(2).map { $0 }
                log(call, !made.isEmpty ? "card" : res.finished ? "no answer" : "unfinished")
                if made.isEmpty {
                    made = [Self.noAnswerCard(question: item.question, finished: res.finished, searched: res.usage.searches > 0,
                                              at: clock.now())]
                }
                for var card in made {
                    card.latency = clock.now().timeIntervalSince(item.askedAt)
                    card.line = item.line
                    add(card)
                }
                succeeded { answerState = pendingQuestions.count > 1 ? .working : .idle }
            } catch {
                // Someone asked and is waiting: say so where the answer would have been, not only in the status line.
                var card = Self.noAnswerCard(question: item.question, finished: false, searched: false, at: clock.now(),
                                             failure: (error as? LLMError)?.kind)
                card.line = item.line
                add(card)
                failed(error) { answerState = .error }
            }
        }
    }

    // MARK: Earlier sessions of the project

    /// The project this session is in and what can be looked through; nil without one, or before it has other sessions.
    private var earlierSessions: (project: Project, index: ProjectIndex)? {
        guard let project = Project.find(meta.project) else { return nil }
        var saved = project.index
        // Never built, or by an older version: built now, once, as this is asked for every few seconds.
        if saved.entries.isEmpty, indexBuiltFor != project.id {
            indexBuiltFor = project.id
            saved = project.sync(with: SessionSummary.all(in: Self.root))
        }
        let index = project.searchable(saved, except: meta.id)
        return index.entries.isEmpty ? nil : (project, index)
    }
    private var indexBuiltFor: String?

    private var checkedEarlier: (index: ProjectIndex, cards: [(entry: ProjectIndex.Entry, card: Card)])?
    /// The card of an earlier session that settled this claim. The sessions are read once, and only when a claim could be settled.
    private func earlierCheck(of claim: String, label: String?) async -> EarlierCheck? {
        let label = label.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } ?? claim
        guard let (project, index) = earlierSessions, EarlierCheck.isSettled(label, claim, in: language, now: clock.now()) else { return nil }
        if checkedEarlier?.index != index {
            let root = Self.root
            checkedEarlier = (index, await Task.detached(priority: .utility) { project.checkedCards(index, library: root) }.value)
        }
        return checkedEarlier?.cards.last { EarlierCheck.answers($0.card, label, claim) }.map { EarlierCheck($0.card, in: $0.entry) }
    }

    /// The cards that rest on this session and the web. What was said in earlier sessions stays out of the map and the
    /// checks, or it could show up as said today.
    private var ownCards: [Card] { cards.filter { $0.moments == nil } }

    /// What earlier sessions have on a question, opened where the cheap model says to look. nil when there are none, or
    /// when looking failed: the question is then answered as in any other session.
    private func lookUp(_ question: String) async -> Recall? {
        guard let project = earlierSessions?.project else { return nil }
        let index = project.searchable(project.sync(with: SessionSummary.all(in: Self.root)), except: meta.id)
        guard !index.entries.isEmpty else { return nil }
        let now = lines.filter { !$0.ask }.suffix(12).map { format($0) }.joined(separator: "\n")
        do {
            let (dto, call) = try await timed("lookup", config.map()) { try await project.choose(question, now: now, index: index, language: language, client: $0) }
            let about = dto.about_earlier == true
            let picks = about ? Project.picks(dto, in: index) : []
            log(call, !picks.isEmpty ? "opened \(picks.count)" : about ? "nothing on it" : "not about earlier")
            return Recall.open(picks, aboutEarlier: about, from: index, in: Self.root, language: language)
        } catch {
            NSLog("[Theseus] Looking through earlier sessions failed: %@", error.localizedDescription)
            return nil
        }
    }

    /// Someone referred to an earlier session: find the moment and show it. Nobody asked, so when it isn't clearly
    /// there, nothing shows. It counts as one of Theseus's own checks.
    private func remind(of meant: String, said: String, from memory: (project: Project, index: ProjectIndex), heardAt: Date, heardLine: Int) {
        guard !recallInFlight, meta.proactivity == .eager || checks.own.count < Proactivity.balancedChecksPer10Min else { return }
        recallInFlight = true
        checks.own.append(clock.now())
        saveChecks()
        Task {
            defer { recallInFlight = false }
            guard let recall = await lookUp(meant), !recall.passages.isEmpty else { return }
            do {
                let (dto, call) = try await timed("earlier", config.cards()) {
                    try await memory.project.answer(meant, mention: said, from: recall, client: $0)
                }
                var card = memory.project.card(dto, recall: recall, question: nil, about: meant, at: clock.now())
                let shown = Set(cards.flatMap { $0.moments ?? [] }.map(\.id))
                let new = (card.moments ?? []).filter { !shown.contains($0.id) }
                // Mostly what another card shows already, such as the answer to a question asked a moment ago.
                guard dto.found == true, new.count * 2 > card.moments?.count ?? 0 else { log(call, dto.found == true ? "shown before" : "not found"); return }
                log(call, "card")
                card.latency = clock.now().timeIntervalSince(heardAt)
                card.line = heardLine
                add(card)
            } catch {
                failed(error) {}
            }
        }
    }

    /// The answer card when research produced none: the model found nothing reliable, or the call
    /// ended before it could answer (then asking again may work). `failure`: what the call failed with.
    nonisolated static func noAnswerCard(question: String, finished: Bool, searched: Bool, at now: Date,
                                         failure: LLMError.Kind? = nil) -> Card {
        let headline = finished ? "No reliable answer found" : "Couldn't finish this one"
        let detail: String
        switch failure {
        case _ where finished:
            detail = searched ? "Theseus searched but couldn't find a trustworthy answer." : "Theseus couldn't find a trustworthy answer."
        case .network: detail = "Theseus couldn't reach Claude. Check the connection, then ask again."
        case .noCredentials, .auth: detail = "Claude didn't accept the API key. Check it in Settings, then ask again."
        case .refusal: detail = "Claude declined to answer this question."
        default: detail = "Ask again."
        }
        return Card(id: newId(), createdAt: now, origin: .direct, question: question, kind: .answer, about: question,
                    headline: headline, detail: detail, verdict: .unclear, confidence: .low, sources: [])
    }

    /// `ending`: the last update of the session, so nothing is left for a later one.
    private func updateMap(ending: Bool = false) async {
        defer { mapInFlight = false }
        mapDirty = false
        lastMapAt = clock.now()
        mapState = .working
        do {
            let before = map
            seedOutlineTopics()
            if map.nodes.count != before.nodes.count { _ = commitMap(before, source: "outline", route: nil) }
            let previousTopic = map.activeTopic
            // The topics the talk has left since the last update, to be finished and tidied.
            var left: [String] = []
            var unread: Error?
            if config.twoCallMap {
                if lastMapLine < lines.count { try await findWhere() }
                left = unfinishedTopics()
                // A topic whose last read failed is still tidied: after a refusal its lines aren't read again.
                for t in left { do { try await addPoints(t) } catch { unread = unread ?? error } }
            } else {
                try await liveStep()
            }
            if let prev = previousTopic, prev != map.activeTopic, !left.contains(prev), map.node(prev) != nil { left.append(prev) }
            for t in left { try await mergeTopic(t) }
            if let unread { throw unread }
            if let t = map.activeTopic, pointsDue(ending: ending) { try await addPoints(t) }
            // Or the active topic has grown for ten minutes.
            if left.isEmpty, let t = map.activeTopic, profile.periodicMerge || isLongChat, shouldMerge(t) { try await mergeTopic(t) }
            if !ending, shouldTidy() { try await tidyMap() }
            succeeded { mapState = .idle }
        } catch {
            failed(error) { mapState = .error }
        }
    }

    /// The live step in one call: routes the new lines and edits their topic.
    private func liveStep() async throws {
        let from = lastMapLine, upTo = lines.count
        let reasoning = reasoningOn
        let before = map
        let (data, call) = try await timed("map", config.map()) {
            try await $0.structured(
                system: inLanguage(Prompts.mapSystem(outline: meta.outline, reasoning: reasoning), notes: reasoning),
                input: windowInput("Latest part of the discussion:", task: Prompts.mapTask(previous: map, cards: ownCards, lastLine: upTo),
                                   words: 400, markFrom: from),
                schema: Prompts.mapEditSchema(reasoning: reasoning), effort: .low, maxTokens: ReplyLimit.mapStep)
        }
        guard let dto = try? JSONDecoder().decode(MapEditDTO.self, from: data) else {
            throw invalid(call, "The argument map update came back as invalid JSON.")
        }
        var dropped: [MapDrop] = []
        map = map.applyingStep(dto, upTo: upTo) { dropped.append($0) }
        lastMapLine = upTo
        if upTo > from, let t = map.activeTopic { topicLines[t, default: []].append(contentsOf: (from + 1)...upTo) }
        log(call, commitMap(before, source: "live", route: dto.route, from: from + 1), dropped: dropped.map(\.rawValue))
        if reasoning, let f = dto.reasoning_flag { raise(f, newFrom: from + 1) }
    }

    /// The quick half of a split step: which topic and point the new lines are on. It adds no points.
    private func findWhere() async throws {
        let from = lastMapLine, upTo = lines.count
        let reasoning = reasoningOn
        let before = map
        let (data, call) = try await timed("where", config.map()) {
            try await $0.structured(
                system: inLanguage(Prompts.mapWhereSystem(outline: meta.outline, reasoning: reasoning), notes: reasoning),
                input: windowInput("Latest part of the discussion:", task: Prompts.mapWhereTask(previous: map, lastLine: upTo),
                                   words: 400, markFrom: from),
                schema: Prompts.mapWhereSchema(reasoning: reasoning), effort: .low, maxTokens: ReplyLimit.mapStep)
        }
        guard var dto = try? JSONDecoder().decode(MapEditDTO.self, from: data) else {
            throw invalid(call, "Following the talk on the map came back as invalid JSON.")
        }
        dto.from_line = dto.from_line.flatMap { $0 > from && $0 <= upTo ? $0 : nil }
        map = map.applyingStep(dto, upTo: upTo)
        // With no topic yet the lines belong nowhere: they are read again next time, so the first topic gets them.
        if map.activeTopic != nil { lastMapLine = upTo }
        // The new lines before a change of subject still belong to the topic it left.
        var start = from + 1
        if let old = before.activeTopic, old != map.activeTopic, let line = dto.from_line {
            topicLines[old, default: []].append(contentsOf: start..<line)
            start = line
        }
        if let t = map.activeTopic {
            topicLines[t, default: []].append(contentsOf: start...upTo)
            if t != before.activeTopic { visitFrom = start }
        }
        log(call, dto.route ?? "")
        _ = commitMap(before, source: "where", route: dto.route, from: start)
        if reasoning, let f = dto.reasoning_flag { raise(f, newFrom: from + 1) }
    }

    /// The slow half: reads what was said on one topic since the last time, together, and edits its points.
    private func addPoints(_ topic: String) async throws {
        let said = linesOn(topic)
        let unread = said.filter { !pointsRead.contains($0.n) }
        // With some of what came before, so a reply isn't read without what it answers.
        var context: [TranscriptLine] = []
        for l in said.reversed() where pointsRead.contains(l.n) && context.reduce(0, { $0 + $1.text.wordCount }) < 400 { context.insert(l, at: 0) }
        let text = (context + unread).sorted { $0.n < $1.n }
            .map { format($0) + (pointsRead.contains($0.n) ? " (context)" : "") }.joined(separator: "\n")
        // About one new point a minute of talk: a short read can add one, a long one up to the profile's limit.
        // With nothing new said (a card came in), nothing is added.
        let words = unread.reduce(0) { $0 + $1.text.wordCount }
        let before = map, shown = cardsOn(topic), maxNew = unread.isEmpty ? 0 : Self.newPoints(for: words, limit: profile.maxNewPoints)
        let data: Data, call: CallRecord
        do {
            (data, call) = try await timed("points", config.map()) {
                try await $0.structured(
                    system: inLanguage(Prompts.mapPointsSystem(outline: meta.outline)),
                    input: .task(Prompts.mapPointsTask(map: map, topic: topic, lines: text.isEmpty ? "(nothing new)" : text, cards: shown,
                                                       newWords: words, maxNew: maxNew)),
                    schema: Prompts.mapPointsSchema, effort: .low, maxTokens: ReplyLimit.points)
            }
        } catch let e as LLMError where e.kind == .refusal {
            pointsRead.formUnion(unread.map(\.n))   // it would decline them again
            declined.formUnion(unread.map(\.n))
            throw e
        }
        guard let dto = try? JSONDecoder().decode(MapEditDTO.self, from: data) else {
            throw invalid(call, "The argument map's points came back as invalid JSON.")
        }
        var dropped: [MapDrop] = []
        map = map.applyingPoints(dto, topic: topic, upTo: lines.count, maxNew: maxNew) { dropped.append($0) }
        pointsRead.formUnion(unread.map(\.n))
        cardsInPoints.formUnion(shown.map(\.id))
        log(call, commitMap(before, source: "points:\(topic)", route: nil), dropped: dropped.map(\.rawValue))
    }

    /// Lines the router assigned to each topic.
    private var topicLines: [String: [Int]] = [:]
    /// Lines whose points are on the map (split step), and the cards a read of their topic has been shown.
    private var pointsRead: Set<Int> = []
    /// Lines Claude declined to read for the map.
    private var declined: Set<Int> = []
    private var cardsInPoints: Set<String> = []
    /// The first line of this visit to the active topic.
    private var visitFrom = 0

    /// What was said on a topic, also on those the global pass has since put under it.
    private func linesOn(_ topic: String) -> [TranscriptLine] {
        let ids = map.subtree(topic), folded = map.aliases ?? [:]   // a sub-topic folded into another point keeps its lines
        return Set(topicLines.filter { ids.contains(folded[$0.key] ?? $0.key) }.values.joined()).sorted()
            .filter { $0 >= 1 && $0 <= lines.count }.map { lines[$0 - 1] }
    }

    /// The cards about a topic: linked to one of its points, or shown while it was being discussed.
    private func cardsOn(_ topic: String) -> [Card] {
        let onMap = cards.byNode(map), said = Set(linesOn(topic).map(\.n))
        let linked = Set(map.subtree(topic).flatMap { onMap[$0] ?? [] }.map(\.id))
        return ownCards.filter { c in linked.contains(c.id) || c.line.map { said.contains($0) } ?? false }.suffix(12)
    }

    private func unreadWords(_ topic: String) -> Int {
        linesOn(topic).filter { !pointsRead.contains($0.n) }.reduce(0) { $0 + $1.text.wordCount }
    }

    /// How many points one read may add: one for up to 100 new words (about 40 seconds of talk), one more for each
    /// 100 after that.
    nonisolated static func newPoints(for words: Int, limit: Int) -> Int { min(limit, max(1, (words + 99) / 100)) }

    /// Two calls: the active topic has talk whose points aren't on the map yet, and it has waited long enough.
    private func pointsDue(ending: Bool = false) -> Bool {
        guard config.twoCallMap, let topic = map.activeTopic, map.node(topic) != nil else { return false }
        let unread = linesOn(topic).filter { !pointsRead.contains($0.n) }
        if ending { return !unread.isEmpty || cardsOn(topic).contains { !cardsInPoints.contains($0.id) } }
        // The wait counts from this visit's first words, not from a short remark left over from an earlier one.
        guard let first = unread.first(where: { $0.n >= visitFrom }) ?? unread.first, unreadWords(topic) >= mapMinNewWords else { return false }
        let wait = map.children(of: topic).isEmpty ? profile.pointsInterval / 2 : profile.pointsInterval
        return clock.now().timeIntervalSince(first.at) >= wait
    }

    /// Split step: topics the talk has left with more than a passing remark still to be read.
    private func unfinishedTopics() -> [String] {
        guard config.twoCallMap else { return [] }
        // The topics under "Earlier topics" count one by one.
        let topics = map.topics.flatMap { t in
            t.id == ArgumentMap.earlierTopicsId ? map.children(of: t.id).filter { $0.type == .thread } : [t]
        }
        return topics.map(\.id).filter { $0 != map.activeTopic && unreadWords($0) >= mapMinNewWords }
    }

    private var lastMergeAt: [String: Date] = [:]
    private var nodesAtLastMerge: [String: Int] = [:]
    /// The merger's and the global pass's 10 minutes count from here: the session's start, or when it was continued
    /// (the time in between is no reason to tidy at once).
    private var mapClockStart: Date

    private func startMapClock(at now: Date) {
        mapClockStart = now
        lastTidyAt = now
    }

    private func shouldMerge(_ topic: String) -> Bool {
        let since = clock.now().timeIntervalSince(lastMergeAt[topic] ?? mapClockStart)
        let grown = map.subtree(topic).count - (nodesAtLastMerge[topic] ?? 0)
        // Every ~10 minutes on a long topic, or sooner once it is over the ~10-node glance budget.
        return (since > 600 && grown >= 6) || (since > 180 && map.subtree(topic).count > 14 && grown >= 3)
    }

    /// The per-topic merger: one topic's subtree plus what was said on it, never the whole map.
    private func mergeTopic(_ topic: String) async throws {
        lastMergeAt[topic] = clock.now()
        guard map.subtree(topic).count >= 3 else { return }
        let before = map
        var picked: [TranscriptLine] = []
        var words = 0
        for l in linesOn(topic).reversed() {
            picked.insert(l, at: 0)
            words += l.text.wordCount
            if words > 1800 { break }
        }
        // When the topic is longer than that, the merger is told so, and can't correct a point from before.
        let saidFrom = picked.first.flatMap { $0.n > (linesOn(topic).first?.n ?? $0.n) ? $0.n : nil } ?? 0
        let said = picked.isEmpty ? "(not available)"
            : (saidFrom > 0 ? "(lines before L\(saidFrom) are not shown: leave the label and summary of points from before then as they are)\n" : "")
                + picked.map { format($0) }.joined(separator: "\n")
        let (data, call) = try await timed("merge", config.map()) {
            try await $0.structured(
                system: inLanguage(Prompts.mapMergeSystem(outline: meta.outline)),
                input: .task(Prompts.mapMergeTask(map: map, topic: topic, lines: said, cards: cardsOn(topic))),
                schema: Prompts.mapMergeSchema, effort: .medium, maxTokens: ReplyLimit.merge)
        }
        guard let dto = try? JSONDecoder().decode(MapMergeDTO.self, from: data) else {
            _ = invalid(call, "The topic's tidy came back as invalid JSON.")
            return
        }
        map = map.applyingMerge(dto, topic: topic, atLine: lines.count, maxGaps: profile.gapsPerTopic, saidFrom: saidFrom)
        // A split topic takes the lines said on it (from its first node on) with it. Not those whose points aren't on
        // the map yet: they are still read for the topic they were said on.
        for t in map.topics.map(\.id) where before.node(t) == nil {
            let from = map.node(t)?.firstLine ?? 0
            topicLines[t] = (topicLines[topic] ?? []).filter { $0 >= from && (!config.twoCallMap || pointsRead.contains($0)) }
            nodesAtLastMerge[t] = map.subtree(t).count
            lastMergeAt[t] = clock.now()
        }
        nodesAtLastMerge[topic] = map.subtree(topic).count
        log(call, commitMap(before, source: "merge:\(topic)", route: nil))
    }

    /// Save the map, log what changed (with the old values, so it can be undone), tell listeners.
    /// `from`: the first of the lines just read that is on the active topic.
    /// Returns what changed in a few words, for the call log: "2 added, 1 changed, 0 folded".
    /// `upTo`: the last line read, when that isn't the newest (an import).
    private func commitMap(_ before: ArgumentMap, source: String, route: String?, from: Int? = nil, upTo: Int? = nil) -> String {
        let changes = ArgumentMap.changes(from: before, to: map)
        func count(_ kind: String) -> Int { changes.filter { $0["change"] as? String == kind }.count }
        let oldParent = Dictionary(before.nodes.map { ($0.id, $0.parent) }, uniquingKeysWith: { a, _ in a })
        for n in map.nodes where n.type == .thread && oldParent[n.id] != n.parent { settledAt[n.id] = clock.now() }
        if !changes.isEmpty || route != nil {
            var entry: [String: Any] = ["at": ISO8601DateFormatter().string(from: clock.now()), "line": upTo ?? lines.count,
                                        "source": source, "changes": changes]
            if let route {
                entry["route"] = route; entry["active_topic"] = map.activeTopic ?? ""
                entry["current"] = map.currentNodeId   // so playback can show where the talk was
                if let from { entry["from_line"] = from }   // where a chapter would start
            }
            if let data = try? JSONSerialization.data(withJSONObject: entry),
               let line = String(data: data, encoding: .utf8) {
                saved(Files.append(line + "\n", to: dir.appendingPathComponent("map-edits.jsonl")), "the map log")
            }
        }
        saveMap()
        onEvent?(.map(map, upToLine: upTo ?? lines.count))
        return "\(count("add")) added, \(count("update")) changed, \(count("archive")) folded"
    }

    /// With an outline and no topics yet, its top-level items become topics "not discussed yet".
    private func seedOutlineTopics() {
        guard map.topics.isEmpty, !meta.outline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let items = Outline.topics(meta.outline)
        guard !items.isEmpty else { return }
        var m = map
        if m.rootId == nil {
            m.nodes.insert(MapNode(id: "root", parent: "", type: .root, label: m.centralQuestion.isEmpty ? "Discussion" : m.centralQuestion,
                                   summary: "", drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 0), at: 0)
        }
        for (i, t) in items.prefix(8).enumerated() {
            m.nodes.append(MapNode(id: "t-outline-\(i + 1)", parent: m.rootId!, type: .thread, label: t, summary: "",
                                   drift: .onTrack, evidence: .none, cardId: "", branchedFrom: "", firstLine: 0))
        }
        map = m
    }

    /// The 10-minute global-pass clock starts when the session does.
    private var lastTidyAt: Date
    private var tidiedOnce = false
    /// When each topic last changed parent (split, grouped or moved). The global pass leaves a
    /// topic where it is for 10 minutes after that, so the map doesn't keep re-nesting.
    private var settledAt: [String: Date] = [:]
    private var questionChangedAt = Date.distantPast

    /// The global pass: every ~10 minutes when new topics appeared, or sooner when the top level is crowded.
    private func shouldTidy() -> Bool {
        let since = clock.now().timeIntervalSince(lastTidyAt)
        let topics = map.topics.count
        // Not before there is something to organise: a fresh map keeps its first question for a while.
        guard lines.count >= 12 else { return false }
        // Short chats: set the central question once the small talk is over (~3 minutes in).
        if let first = profile.firstQuestionAfter, !tidiedOnce,
           clock.now().timeIntervalSince(meta.createdAt) > first,
           map.centralQuestion.isEmpty || map.centralQuestion == "Discussion" { return true }
        // Short chats regroup at the end (tidyAtEnd), until they run long.
        guard profile.periodicMerge || isLongChat else { return false }
        if topics > ArgumentMap.maxTopics && since > 120 { return true }
        // Every ~10 minutes: keeps the central question covering the whole discussion, not just its opening.
        return since > 600 && topics > 1
    }

    /// The global pass: sees only the topic outline. Regroups topics and fixes the central question.
    private func tidyMap() async throws {
        lastTidyAt = clock.now()
        tidiedOnce = true
        let before = map
        let (data, call) = try await timed("tidy", config.map()) {
            try await $0.structured(
                system: inLanguage(Prompts.mapTidySystem(outline: meta.outline)),
                input: .task(Prompts.mapTidyTask(map: map)),
                schema: Prompts.mapTidySchema, effort: .medium, maxTokens: ReplyLimit.tidy)
        }
        guard var dto = try? JSONDecoder().decode(MapTidyDTO.self, from: data) else {
            _ = invalid(call, "The map's tidy came back as invalid JSON.")
            return
        }
        // A stable central question: change it at most every 10 minutes.
        if clock.now().timeIntervalSince(questionChangedAt) < 600 && !map.centralQuestion.isEmpty
            && map.centralQuestion != "Discussion" { dto.central_question = "" }
        let frozen = Set(settledAt.filter { clock.now().timeIntervalSince($0.value) < 600 }.keys)
        map = map.applying(dto, frozen: frozen)
        if map.centralQuestion != before.centralQuestion { questionChangedAt = clock.now() }
        if let t = map.activeTopic, map.topLevel(of: t) != t { map.activeTopic = map.reopenTopic(of: t) }
        log(call, commitMap(before, source: "global", route: nil))
    }

    // MARK: Reasoning notes (Reasoning.swift)

    private var reasoningInFlight = false
    private var lastNoteAt = Date.distantPast
    private var heldFlags: [ReasoningFlag] = []

    /// Only on Eager. Otherwise the map step isn't asked for flags either, so nothing is spent on them.
    var reasoningOn: Bool { config.reasoningNotes && meta.proactivity.showsReasoningNotes && !overCostCeiling }

    /// The map step noticed something in the new lines: have it reviewed now, or once the last note has had its time.
    private func raise(_ dto: ReasoningFlagDTO, newFrom: Int) {
        let quote = (dto.quote ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let issue = (dto.issue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !quote.isEmpty, !issue.isEmpty else { return }
        let flag = ReasoningFlag(line: dto.line ?? 0, quote: quote, issue: issue, raisedAt: clock.now())
        // Context lines were looked at last time, and a point already noted (or dismissed) isn't raised again.
        guard let line = ReasoningRules.find(quote, near: dto.line, in: lines), line >= newFrom - 1 else {
            onEvent?(.flag(flag, outcome: "not raised: the quote isn't in the new lines"))
            return
        }
        guard !notes.contains(where: { ReasoningRules.overlaps($0.quote, quote) }) else {
            onEvent?(.flag(flag, outcome: "not raised: already noted"))
            return
        }
        heldFlags.append(flag)
        checkReasoningIfDue()
    }

    private func checkReasoningIfDue() {
        let now = clock.now()
        heldFlags.removeAll { f in
            let stale = now.timeIntervalSince(f.raisedAt) > flagLifetime
            if stale { onEvent?(.flag(f, outcome: "not reviewed: the talk had moved on")) }
            return stale
        }
        guard !heldFlags.isEmpty, !reasoningInFlight, !winding, !paused, reasoningOn,
              now >= backoffUntil, now.timeIntervalSince(lastNoteAt) >= noteCooldown else { return }
        let flag = heldFlags.removeFirst()
        reasoningInFlight = true
        Task {
            await self.review(flag)
            self.reasoningInFlight = false
            self.checkReasoningIfDue()   // nothing came of it: the next one needn't wait
        }
    }

    /// End of a session: review what is still waiting, at most two so the recap isn't kept waiting.
    private func checkHeldFlags() async {
        while reasoningInFlight { try? await Task.sleep(nanoseconds: 100_000_000) }
        guard reasoningOn else { return }
        reasoningInFlight = true
        defer { reasoningInFlight = false }
        for flag in heldFlags.suffix(2) { await review(flag) }
        heldFlags = []
    }

    /// The card model looks at one flag, without web search, and writes the note or drops it.
    private func review(_ flag: ReasoningFlag) async {
        do {
            let (data, call) = try await timed("reasoning", config.cards()) {
                try await $0.structured(
                    system: inLanguage(Prompts.reasoningSystem(outline: meta.outline), notes: true),
                    input: windowInput("The discussion so far:", task: Prompts.reasoningTask(flag: flag, notes: notes, map: map), words: 1200),
                    schema: Prompts.reasoningSchema, effort: .medium, fallback: false)   // as for cards: only this model's judgement is shown
            }
            guard let dto = try? JSONDecoder().decode(ReasoningNoteDTO.self, from: data) else {
                throw invalid(call, "The reasoning note came back as invalid JSON.")
            }
            switch ReasoningRules.note(from: dto, lines: lines, names: meta.speakerNames ?? [:], existing: notes,
                                       sums: language.sumNotes, at: clock.now()) {
            case .note(var note):
                log(call, "note")
                let node = note.mapNodeId.map { map.aliases?[$0] ?? $0 }
                note.mapNodeId = node.flatMap { $0 != map.rootId && map.node($0) != nil ? $0 : nil }
                note.latency = clock.now().timeIntervalSince(flag.raisedAt)
                lastNoteAt = clock.now()
                notes.append(note)
                saveNotes()
                onEvent?(.flag(flag, outcome: "shown", reason: dto.reason))
                onEvent?(.note(note, atLine: lines.count))
            case .dropped(let why):
                log(call, "no note")
                onEvent?(.flag(flag, outcome: why, reason: dto.reason))
            }
            succeeded {}
        } catch {
            onEvent?(.flag(flag, outcome: "the review failed"))
            failed(error) {}
        }
    }

    func dismissNote(_ id: String) { setNote(id, dismissed: true) }
    func restoreNote(_ id: String) { setNote(id, dismissed: false) }

    private func setNote(_ id: String, dismissed: Bool) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].dismissed = dismissed
        if !dismissed { notes[i].faded = false; notes[i].createdAt = clock.now() }
        saveNotes()
    }

    // MARK: Cards

    /// The model's show_cards input as cards, with the accuracy rules applied. Returns the cards and why
    /// others were dropped. Pure (no session state), so the rules can be unit tested.
    /// `recall`: what was opened from earlier sessions of the project, for a question. A source that is one of its lines
    /// becomes a moment, if the words are really there.
    nonisolated static func cards(from res: ResearchResult, origin: CardOrigin, question: String?, recall: Recall? = nil,
                                  at now: Date) -> (cards: [Card], dropped: [CardDrop]) {
        guard let data = res.cardsJSON, let dto = try? JSONDecoder().decode(CardsDTO.self, from: data) else { return ([], []) }
        var dropped: [CardDrop] = []
        let cards = (dto.cards ?? []).compactMap { (c: CardsDTO.CardDTO) -> Card? in
            guard let headline = c.headline?.trimmingCharacters(in: .whitespacesAndNewlines), !headline.isEmpty else { return nil }
            // Only URLs this turn's web search returned: anything else may be made up.
            let sources: [CardSource] = (c.sources ?? []).compactMap { (s: CardsDTO.CardDTO.SourceDTO) -> CardSource? in
                guard let url = s.url, url.hasPrefix("http"), res.searchedURLs[HTTP.normalizeURL(url)] != nil else { return nil }
                let title = (s.title ?? "").isEmpty ? hostName(url) : s.title!
                return CardSource(title: title, url: url, fromSearch: true)
            }.prefix(3).map { $0 }
            let moments = recall?.moments((c.sources ?? []).filter { !($0.url ?? "").hasPrefix("http") }.map { ($0.url ?? "", $0.title ?? "") }) ?? []
            // With nothing from the web either, it is about the earlier sessions: what they say, or that they don't.
            let fromEarlier = recall != nil && (!moments.isEmpty || sources.isEmpty && res.usage.searches == 0)
            var confidence = Confidence(rawValue: c.confidence ?? "") ?? .low
            // A question Claude was sure of and didn't look up: the card says so, instead of "couldn't verify".
            let unsearched = origin == .direct && confidence == .high && sources.isEmpty && res.usage.searches == 0 && !fromEarlier
            // A card with no source from a real search this turn can't be shown as confident.
            // Neither can one that claims to know what was said earlier when none of its quotes are there.
            if sources.isEmpty, moments.isEmpty, !fromEarlier || confidence == .high || !(c.sources ?? []).isEmpty { confidence = .low }
            let verdict = Verdict(rawValue: c.verdict ?? "") ?? .unclear
            // No wrong cards: an unprompted card must be backed by a real search and not be a guess, and telling
            // people they are wrong takes strong evidence. (Answers to direct questions still show, marked
            // low confidence, because someone asked.)
            let problem: CardDrop? = sources.isEmpty ? .noSource : confidence == .low ? .lowConfidence
                : (c.detail ?? "").trimmingCharacters(in: .whitespaces).isEmpty ? .noDetail
                : verdict == .disputed && confidence != .high ? .weakDispute : nil
            if origin == .proactive, let problem {
                dropped.append(problem)
                return nil
            }
            let nodeId = (c.map_node_id ?? "").trimmingCharacters(in: .whitespaces)
            return Card(id: newId(), createdAt: now, origin: origin, question: question,
                        kind: CardKind(rawValue: c.kind ?? "") ?? (origin == .direct ? .answer : .factCheck),
                        about: c.about ?? "", headline: headline, detail: c.detail ?? "",
                        verdict: verdict, confidence: confidence, sources: sources,
                        // The map's badges mean a point was researched.
                        mapNodeId: nodeId.isEmpty || unsearched ? nil : nodeId, unsearched: unsearched ? true : nil,
                        checksNode: c.checks_node == true && !nodeId.isEmpty && !unsearched ? true : nil,
                        moments: fromEarlier ? moments : nil)
        }
        return (cards, dropped)
    }

    private func add(_ card: Card) {
        var card = card
        // The research model may name a node the map has since folded into another: badge that one.
        if let raw = card.mapNodeId { card.mapNodeId = map.aliases?[raw] ?? raw }
        if card.moments != nil { card.mapNodeId = nil; card.checksNode = nil }
        cards.append(card)
        saveCards()
        onEvent?(.card(card, atLine: lines.count))
        guard card.moments == nil else { return }   // nothing in it was said here, so it isn't the map's
        // Link the evidence into the map right away; the next map refresh keeps it.
        if map.link(card) { saveMap() }
        mapDirty = true
    }

    func setPinned(_ id: String, _ pinned: Bool) {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[i].pinned = pinned
        if pinned { cards[i].dismissed = false }
        saveCards()
    }

    func dismiss(_ id: String) {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[i].dismissed = true
        cards[i].pinned = false
        saveCards()
    }

    func restore(_ id: String) {
        guard let i = cards.firstIndex(where: { $0.id == id }) else { return }
        cards[i].dismissed = false
        cards[i].pinned = true // restored cards stay until dismissed
        saveCards()
    }

    // MARK: Status / persistence

    private func succeeded(_ update: () -> Void) {
        update()
        lastOkAt = clock.now()
    }

    private func reportError(_ message: String) {
        lastError = message
        lastErrorAt = clock.now()
        NSLog("[Theseus] %@", message)
    }

    private func failed(_ error: Error, _ update: () -> Void) {
        update()
        let e = error as? LLMError
        reportError(e?.message ?? error.localizedDescription)
        switch e?.kind {
        case .rateLimit: backoffUntil = clock.now().addingTimeInterval(30)
        case .auth, .noCredentials: backoffUntil = clock.now().addingTimeInterval(60)
        default: break
        }
    }

    private func record(_ u: Usage, model: String) {
        usage = usage + u
        usageByModel[model] = (usageByModel[model] ?? Usage()) + u
        saved(Files.writeJSON(usageByModel, to: dir.appendingPathComponent("usage.json")), "the usage")
        saveSummary()   // keeps the cost in summary.json current
    }

    /// Estimated spend so far, in US$.
    var estimatedCost: Double { usageByModel.values.reduce(0) { $0 + $1.cost } }

    /// Reports the first failed write of the session (a full disk, a folder that went away) in the status line.
    /// The write itself is skipped once the session was replaced by a copy from another device.
    private func saved(_ write: @autoclosure () -> Bool, _ what: String) {
        guard !abandoned, !write(), !writeFailureReported else { return }
        writeFailureReported = true
        reportError("Couldn't save \(what) to \(dir.path). Check that the disk has space.")
    }

    func saveMeta() { saved(Files.writeJSON(meta, to: dir.appendingPathComponent("meta.json")), "the session"); saveSummary() }
    private func saveCards() { saved(Files.writeJSON(cards, to: dir.appendingPathComponent("cards.json")), "the cards"); saveSummary() }
    private func saveNotes() { saved(Files.writeJSON(notes, to: dir.appendingPathComponent("notes.json")), "the reasoning notes"); saveSummary() }
    private func saveClaims() { saved(Files.writeJSON(claims, to: dir.appendingPathComponent("claims.json")), "the claims to check") }
    private func saveChecks() { saved(Files.writeJSON(checks, to: dir.appendingPathComponent("checks.json")), "the checks") }
    private func saveMap() { saved(Files.writeJSON(map, to: dir.appendingPathComponent("map.json")), "the map"); saveSummary() }
    /// The session list's entry (summary.json): title, length, topics, card count.
    private func saveSummary() {
        saved(Files.writeJSON(summary, to: dir.appendingPathComponent("summary.json")), "the session summary")
    }
    var summary: SessionSummary { SessionSummary.make(meta: meta, lines: lines, cards: cards, notes: notes, map: map, dir: dir, cost: estimatedCost) }
    var recap: Recap { Recap.make(meta: meta, lines: lines, cards: cards, notes: notes, map: map) }

    func rename(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        meta.title = t
        saveMeta()
    }
    nonisolated private static func newId() -> String { "card-" + UUID().uuidString.prefix(8).lowercased() }
}

// MARK: - Import

/// What reading a recording needs of its session (`ImportRunner`, which decides what is read when). The scheduler, the
/// wake phrase and cards have no part in it.
extension Session {
    /// Lines of the recording, each at the time it was said.
    func importLines(_ said: [TimedUtterance]) {
        for u in said {
            let line = TranscriptLine(n: lines.count + 1, at: meta.createdAt.addingTimeInterval(u.start), text: u.text, source: .replay, speaker: u.speaker)
            lines.append(line)
            saved(Files.appendLine(line, to: dir.appendingPathComponent("transcript.jsonl")), "the transcript")
            onEvent?(.line(line))
        }
    }

    /// Carrying on with an import: the lines and the map as the import noted them down.
    func importRestore(_ said: [TimedUtterance], map noted: ArgumentMap) {
        lines = []
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("transcript.jsonl"))
        importLines(said)
        // A line that was only half written when the app stopped would spoil the next one.
        for name in ["calls.jsonl", "map-edits.jsonl"] {
            let url = dir.appendingPathComponent(name)
            if let last = (try? Data(contentsOf: url))?.last, last != 0x0A { Files.append("\n", to: url) }
        }
        map = noted
        saveMap()
    }

    /// One call on the map model, `line` being the last line it reads. The caller logs what came of it (`importLog`).
    func importCall<T: Decodable>(_ step: String, line: Int, as: T.Type, system: String, input: PromptInput, schema: [String: Any],
                                  effort: Effort, maxTokens: Int) async throws -> (T, CallRecord) {
        let (data, call) = try await timed(step, config.map(), line: line) {
            try await $0.structured(system: inLanguage(system), input: input, schema: schema, effort: effort, maxTokens: maxTokens)
        }
        guard let reply = try? JSONDecoder().decode(T.self, from: data) else { throw invalid(call, "The \(step) reply came back as invalid JSON.") }
        return (reply, call)
    }

    func importLog(_ call: CallRecord, _ outcome: String, dropped: [MapDrop] = []) { log(call, outcome, dropped: dropped.map(\.rawValue)) }

    /// Changes the map as it is now (other topics may have changed while a call ran) and saves it. Returns what changed.
    @discardableResult
    func importEdit(_ source: String, route: String? = nil, from: Int? = nil, upTo: Int, _ edit: (ArgumentMap) -> ArgumentMap) -> String {
        let before = map
        map = edit(before)
        return commitMap(before, source: source, route: route, from: from, upTo: upTo)
    }

    /// Everything was read but what Claude declined, which the map keeps as it does after a live session: it can't be found
    /// from another session, and has to be said there.
    func importFinished(declined lines: [Int]) {
        declined = Set(lines)
        pointsRead = Set(self.lines.map(\.n))
        map.unread = lines.sorted()
        saveMap()
        saveMeta()
    }

    func importFormat(_ line: TranscriptLine) -> String { format(line) }
}

// MARK: - Clock and events

/// The session's sense of time. The app uses the wall clock; the CLI drives a manual clock
/// so a 10-minute transcript can replay in seconds with the same pacing rules.
protocol SessionClock: AnyObject {
    func now() -> Date
}

final class SystemClock: SessionClock {
    func now() -> Date { Date() }
}

/// Time moves only when told to.
final class ManualClock: SessionClock {
    private(set) var current: Date
    init(start: Date = Date()) { current = start }
    func now() -> Date { current }
    func set(_ date: Date) { if date > current { current = date } }
}

/// Wall time sped up by a factor.
final class ScaledClock: SessionClock {
    private let start = Date(), base: Date
    let speed: Double
    init(speed: Double, from base: Date = Date()) { self.speed = max(0.1, speed); self.base = base }
    func now() -> Date { base.addingTimeInterval(Date().timeIntervalSince(start) * speed) }
}

/// What came of looking up a claim for an unprompted card.
enum CheckOutcome: String {
    case card, noCard = "no card", dropped = "dropped by the accuracy rules"
    case refused = "declined by the card model", unfinished
}

enum EngineEvent {
    /// `evidence`: the passages the cheap model found, when it did the searching.
    case checked(claim: String, outcome: CheckOutcome, dropped: [CardDrop], evidence: [Evidence.Passage], atLine: Int)
    /// A claim was left for a tap instead of being checked.
    case listed(ListedClaim, important: Bool, atLine: Int)
    case line(TranscriptLine)
    case callStarted(kind: String, atLine: Int)
    case callFinished(CallRecord)
    case card(Card, atLine: Int)
    case note(ReasoningNote, atLine: Int)
    /// A reasoning flag from the map step, what came of it and, once reviewed, the card model's reason.
    case flag(ReasoningFlag, outcome: String, reason: String? = nil)
    case map(ArgumentMap, upToLine: Int)
}

// MARK: - Playback (Developer: demo recordings without API calls)

extension Session {
    /// Shows a saved run as it happened, for demo recordings: its lines, cards and map states are put in
    /// directly and the scheduler is wound down, so nothing is sent to the model.
    func playbackLine(_ line: TranscriptLine) {
        winding = true
        var l = line
        l.n = lines.count + 1
        l.at = clock.now()
        lines.append(l)
    }

    func playbackCard(_ card: Card) {
        var c = card
        c.createdAt = clock.now()   // fades from now, not from when the run was recorded
        c.dismissed = false
        cards.append(c)
    }

    func playbackNote(_ note: ReasoningNote) {
        var n = note
        n.createdAt = clock.now()
        n.faded = false
        notes.append(n)
    }

    func playbackMap(_ m: ArgumentMap) { map = m }

    /// Screenshots: shows the session as if this were being researched. Nothing is sent.
    func playbackResearching(_ claim: String) {
        checkingClaim = claim
        researchState = .working
        if let listed = claims.last { checkingListed = [listed.id] }
    }
}

extension ArgumentMap {
    /// Applies one `map-edits.jsonl` entry's changes (add, update, archive, question): playback of a saved run.
    func applying(changes: [[String: Any]], activeTopic: String?, current: String? = nil) -> ArgumentMap {
        var m = self
        let decoder = JSONDecoder()
        func node(_ any: Any?) -> MapNode? {
            guard let any, let data = try? JSONSerialization.data(withJSONObject: any) else { return nil }
            return try? decoder.decode(MapNode.self, from: data)
        }
        for c in changes {
            switch c["change"] as? String {
            case "add":
                if let n = node(c["after"]) { m.nodes.removeAll { $0.id == n.id }; m.nodes.append(n) }
            case "update":
                if let n = node(c["after"]), let i = m.nodes.firstIndex(where: { $0.id == n.id }) { m.nodes[i] = n }
            case "archive":
                if let id = c["id"] as? String { m.nodes.removeAll { $0.id == id } }
            case "question":
                m.centralQuestion = c["after"] as? String ?? m.centralQuestion
            default: break
            }
        }
        if let activeTopic, !activeTopic.isEmpty { m.activeTopic = activeTopic }
        if let current, m.node(current) != nil { m.currentNodeId = current }
        if m.node(m.currentNodeId) == nil { m.currentNodeId = m.activeTopic ?? "" }
        return m
    }
}
