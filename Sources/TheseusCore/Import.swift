import Combine
import Foundation

/// How far an import is, saved as import.json in the session folder after every step, in one write. With import-lines.jsonl
/// (the transcript with its real times) it is all a new process needs to carry on, so only calls that were still running
/// when the app stopped are made again.
struct ImportState: Codable {
    static let file = "import.json", linesFile = "import-lines.jsonl"

    var audio: String
    var bytes: Int
    /// How long the recording is.
    var seconds: Double
    /// The transcript is complete.
    var transcribed = false
    /// The topics are found up to this line.
    var walked = 0
    /// Claims were looked for up to this line.
    var looked = 0
    /// The lines said on each topic, in order, and how many of them are on the map.
    var topicLines: [String: [Int]] = [:]
    var read: [String: Int] = [:]
    /// Topics whose points were compared once more with everything said on them.
    var checked: [String] = []
    /// Topics that are finished: read to the end, and tidied.
    var topicsDone: [String] = []
    /// A question for the whole discussion, from the longest topic's read, in case the last pass gives none.
    var question = ""
    var questionLines = 0
    var tidyPasses = 0
    var finished = false
    /// Lines Claude declined to read, so their points are missing.
    var declined: [Int] = []

    /// The lines up to `count` whose points aren't on the map: not read yet, or declined.
    func unread(of count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let done = Set(topicLines.flatMap { $0.value.prefix(read[$0.key] ?? 0) }).subtracting(declined)
        return (1...count).filter { !done.contains($0) }
    }
    var map = ArgumentMap()
    /// Seconds each step took, over every process that worked on it, and in all.
    var took: [String: Double] = [:]
    var worked = 0.0
}

/// Why an import stopped. Starting it again carries on where it was.
enum ImportProblem: LocalizedError, Equatable {
    case noKey, refusedKey(String), noCredit(String), noSpeech, missing(String), unreadable(String), otherFile, failed(String)

    var errorDescription: String? {
        switch self {
        case .noKey: return "There is no Claude API key. Add one in Settings."
        case .refusedKey(let why): return why
        case .noCredit(let why): return "The Claude account has no credit left, or reached its spending limit. \(why)"
        case .noSpeech: return "No speech was found in this recording."
        case .missing(let path): return "The recording isn't there any more: \(path)"
        case .unreadable(let why): return "This recording can't be read: \(why)"
        case .otherFile: return "This session was being made from another recording."
        case .failed(let why): return why
        }
    }

    /// It is about the Claude account, so every other import would stop the same way.
    var isAccount: Bool {
        switch self {
        case .noKey, .refusedKey, .noCredit: return true
        default: return false
        }
    }

    /// A failure that waiting won't fix. nil: worth trying again.
    init?(_ e: LLMError) {
        switch e.kind {
        case .noCredentials: self = .noKey
        case .auth: self = .refusedKey(e.message)
        case .api, .rateLimit:
            if e.status == 402 || e.code == "enforced_spend_limit_reached" || e.message.localizedCaseInsensitiveContains("credit balance") {
                self = .noCredit(e.message)
            } else if let status = e.status, (400..<500).contains(status), ![408, 409, 429].contains(status) {
                self = .failed(e.message)   // the request itself is refused: it would be again
            } else { return nil }
        default: return nil
        }
    }
}

/// Makes an ordinary session from a recording: the transcript with speakers, the argument map, and a list of claims worth
/// checking. No cards, no reasoning notes, no web searches.
///
/// A live map has to look right all the time, so its topics are tidied again and again. Here only the end result counts:
/// 1. The recording is transcribed, and the talk is followed through it in order to find the topics (the live map's
///    "where" call, at the recording's own pace), as fast as lines come.
/// 2. The points of the topics are written side by side, each topic's own talk in order, and each topic is tidied once.
/// 3. One last pass over the topics groups them and gives the discussion its question.
/// Claims are listed alongside. The model calls and prompts are the live session's.
@MainActor
final class ImportRunner: ObservableObject {
    enum Stage: String { case transcribing, topics, points, tidying, claims, done }
    enum Status: Equatable {
        case ready, working, paused
        /// A call failed and is tried again shortly: what went wrong.
        case waiting(String)
        case finished, cancelled, stopped(ImportProblem)
    }

    @Published private(set) var status = Status.ready
    @Published private(set) var stage = Stage.transcribing
    /// 0...1, and about how many seconds are left. Neither goes back.
    @Published private(set) var progress = 0.0
    @Published private(set) var secondsLeft: Double?
    /// The voices couldn't be told apart, so the lines have no speakers: why.
    @Published private(set) var noVoices: String?

    let session: Session
    private(set) var state: ImportState
    private var said: [TimedUtterance] = []
    /// The words in each line, counted once: they are asked for all the time, and Chinese takes a tokenizer to count.
    private var counts: [Int] = []
    private let clock: ManualClock
    private var task: Task<Void, Never>?
    private var paused = false
    private var startedAt = Date(), workedBefore = 0.0
    private var transcribingSince = Date(), transcript = 0.0

    // Tunables
    /// The live map's pace on a long session, also on the phone: an import is never a short chat.
    private let pace = EngineProfile.mac
    /// A topic is read this many words at a time (about two minutes), with this many from before for context.
    static let readWords = 300, contextWords = 400
    /// How often the talk is searched for a claim worth checking. Each look can list one, so a live session's pace on Quiet
    /// (75 s, sooner when someone sounds unsure) missed good ones: 19 claims in 36 minutes, against 29.
    static let lookSeconds = 40.0, lookWords = 50
    /// A topic with more talk than this is asked to be split, minutes. Live it gets several tidies on the way; here only one,
    /// which otherwise folds half an hour into ten points.
    static let longTopic = 10.0
    /// Topics worked on at once.
    static let topicsAtOnce = 6
    static let askForQuestion = "(not set yet: return one, the question that covers the topics discussed at length, at most 15 words)"
    /// Tries before giving up on a reply that can't be used. Lost connections are waited out however long they take.
    static let uselessReplies = 5

    // Tests: another source of lines, and waits that take no time.
    var source: (URL, SessionLanguage, @escaping @Sendable () async throws -> Void) -> AsyncThrowingStream<Recording.Event, Error> = {
        Recording.events(from: $0, language: $1, hold: $2)
    }
    var wait: (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }

    /// What a recording of this length usually takes, before anything about it is known.
    nonisolated static func usual(_ seconds: Double) -> (seconds: Double, dollars: Double) { (20 + seconds * 0.1, 0.005 + seconds / 3600 * 0.17) }

    // MARK: Start, or carry on

    /// A new session in `dir` (default: the library) from an audio file, which is only read.
    /// - date: when it was recorded; nil goes by the file.
    /// - language: what is spoken in it. Saved with the session, so carrying on keeps it.
    init(audio: URL, dir: URL? = nil, date: Date?, title: String? = nil, language: SessionLanguage, config: EngineConfig? = nil, seconds: Double? = nil) throws {
        let length: Double
        guard FileManager.default.fileExists(atPath: audio.path) else { throw ImportProblem.missing(audio.path) }
        do { length = try seconds ?? Recording.seconds(of: audio) } catch { throw ImportProblem.unreadable(error.localizedDescription) }
        guard length > 0 else { throw ImportProblem.unreadable("There is no sound in it.") }
        clock = ManualClock(start: date ?? Date())
        session = Session.create(title: title ?? audio.deletingPathExtension().lastPathComponent, dir: dir, clock: clock, config: config,
                                 tickInterval: nil, language: language)
        session.meta.importedFrom = audio.lastPathComponent
        state = ImportState(audio: audio.path, bytes: Self.bytes(audio), seconds: length)
        session.setProactivity(.quiet)
        try save()
    }

    /// Carries on with the import in `dir`, or nil if there is none there. `audio`: the recording, if it may have moved.
    init?(dir: URL, audio: URL? = nil, config: EngineConfig? = nil) throws {
        guard var saved = Files.readJSON(dir.appendingPathComponent(ImportState.file), as: ImportState.self),
              let meta = Files.readJSON(dir.appendingPathComponent("meta.json"), as: SessionMeta.self) else { return nil }
        if let audio {
            guard Self.bytes(audio) == saved.bytes else { throw ImportProblem.otherFile }
            saved.audio = audio.path
        }
        clock = ManualClock(start: meta.createdAt)
        guard let s = Session.open(dir: dir, clock: clock, config: config, tickInterval: nil) else { return nil }
        session = s
        state = saved
        let text = (try? String(contentsOf: dir.appendingPathComponent(ImportState.linesFile), encoding: .utf8)) ?? ""
        said = text.split(separator: "\n").compactMap { try? JSONDecoder().decode(TimedUtterance.self, from: Data($0.utf8)) }
        counts = said.map(\.text.wordCount)
        guard said.count >= max(saved.walked, saved.looked) else { throw ImportProblem.failed("The saved transcript is damaged. Import the recording again.") }
        // A line that was only half written when the app stopped would spoil the next one.
        if !text.isEmpty, !text.hasSuffix("\n") {
            let whole = said.compactMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) + "\n" }.joined()
            try Data(whole.utf8).write(to: dir.appendingPathComponent(ImportState.linesFile), options: .atomic)
        }
        workedBefore = saved.worked
        if !saved.finished { s.importRestore(said, map: saved.map) }
        update()
        if saved.finished { status = .finished }
    }

    private static func bytes(_ url: URL) -> Int { (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 }

    /// Works until the session is finished, the import is cancelled, or something stops it: `status` says which.
    func run() async {
        guard task == nil, status != .finished else { return }
        status = paused ? .paused : .working
        workedBefore = state.worked
        startedAt = Date()
        let work = Task { await self.work() }
        task = work
        await work.value
        task = nil
    }

    /// Starts no more calls and reads no more audio until `resume()`. What is running finishes.
    func pause() { paused = true; if task != nil { status = .paused } }
    func resume() { paused = false; if task != nil { status = .working } }
    /// Stops at once. What is done stays, so it can be carried on.
    func cancel() { task?.cancel() }

    private func work() async {
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                if !state.transcribed { group.addTask { try await self.transcribe() } }
                group.addTask { try await self.listClaims() }
                group.addTask {
                    try await self.followTalk()
                    try await self.readTopics()
                    try await self.tidy()
                }
                for try await _ in group {}   // the first that fails stops the others (`waitForAll` would let them go on)
            }
            state.finished = true
            session.importFinished(declined: state.declined)
            try save()
            status = .finished
            update()
        } catch {
            try? save()
            if let problem = error as? ImportProblem { status = .stopped(problem) }
            else if error is CancellationError || Task.isCancelled { status = .cancelled }
            else { status = .stopped(.failed(error.localizedDescription)) }
        }
    }

    /// Holds here while paused. Throws once cancelled.
    private func hold() async throws {
        while paused { try await Task.sleep(for: .milliseconds(100)) }
        try Task.checkCancellation()
    }

    private func save() throws {
        state.map = session.map
        state.worked = workedBefore + (task == nil ? 0 : Date().timeIntervalSince(startedAt))
        guard Files.writeJSON(state, to: session.dir.appendingPathComponent(ImportState.file)) else {
            throw ImportProblem.failed("Couldn't save to \(session.dir.path). Check that the disk has space.")
        }
        update()
    }

    /// Adds how long a step took to the time it took in earlier processes.
    private func timing<T>(_ step: String, _ body: () async throws -> T) async throws -> T {
        let before = state.took[step] ?? 0, began = Date()
        defer { state.took[step] = before + Date().timeIntervalSince(began) }
        return try await body()
    }

    /// Makes a call until it works: a lost connection or a busy server is waited out, longer each time. Throws what
    /// waiting can't fix, and `.refusal`, which the caller deals with.
    /// `needed`: without it the import can't go on. Otherwise a reply that stays useless is thrown to the caller too.
    private func untilItWorks<T>(needed: Bool = true, _ call: () async throws -> T) async throws -> T {
        var failures = 0, useless = 0
        while true {
            try await hold()
            do {
                let value = try await call()
                if case .waiting = status { status = .working }
                return value
            } catch let e as LLMError {
                try Task.checkCancellation()   // a call that was cut off by it says "network"
                if e.kind == .refusal { throw e }
                if let problem = ImportProblem(e) { throw problem }
                if e.kind == .format || e.kind == .cutOff { useless += 1 }
                if useless >= (needed ? Self.uselessReplies : 2) { throw needed ? ImportProblem.failed(e.message) : e }
                failures += 1
                if !paused { status = .waiting(e.message) }
                try await wait(Self.waitAfter(failures))
            }
        }
    }

    /// 2, 5, 10, 20, 40, 80, then every 2 minutes.
    nonisolated static func waitAfter(_ failures: Int) -> TimeInterval { failures <= 1 ? 2 : min(120, 5 * pow(2, Double(failures - 2))) }

    // MARK: 1. The transcript

    private func transcribe() async throws {
        transcribingSince = Date()
        // Carrying on: the recording is read again from the start (that is free, and keeps every voice's number), and
        // what is already there stays as it is.
        let had = said.last?.end ?? 0
        guard FileManager.default.fileExists(atPath: state.audio) else { throw ImportProblem.missing(state.audio) }
        try await timing("transcript") {
            do {
                for try await event in source(URL(fileURLWithPath: state.audio), session.language, { [weak self] in try await self?.hold() }) {
                    switch event {
                    case .lines(let lines): try add(lines.filter { ($0.start + $0.end) / 2 > had })
                    case .progress(let p): transcript = p; update()
                    case .noVoices(let why): noVoices = why
                    }
                }
            } catch let e where !(e is CancellationError) && !(e is ImportProblem) {
                throw ImportProblem.unreadable(e.localizedDescription)
            }
            try Task.checkCancellation()   // a stream that is cancelled just ends
        }
        guard !said.isEmpty else { throw ImportProblem.noSpeech }
        state.transcribed = true
        try save()
    }

    private func add(_ lines: [TimedUtterance]) throws {
        for line in lines {
            guard Files.appendLine(line, to: session.dir.appendingPathComponent(ImportState.linesFile)) else {
                throw ImportProblem.failed("Couldn't save the transcript to \(session.dir.path). Check that the disk has space.")
            }
        }
        said += lines
        counts += lines.map(\.text.wordCount)
        session.importLines(lines)
    }

    /// The next lines after line `n` that make a step: at least this many words over at least this much time, or
    /// whatever is left at the end. Waits for the transcript to get there. nil when there is no more.
    private func nextStep(after n: Int, beyond tried: Int = 0, seconds: TimeInterval, words: Int) async throws -> Int? {
        while true {
            try await hold()
            var count = 0
            for i in n..<max(n, said.count) {
                count += counts[i]
                if i + 1 > tried, count >= words, said[i].end - said[n].start >= seconds { return i + 1 }
            }
            if state.transcribed { return said.count > max(n, tried) ? said.count : nil }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    // MARK: 2. The topics, in order

    private func followTalk() async throws {
        try await timing("topics") {
            var tried = 0
            while let upTo = try await nextStep(after: state.walked, beyond: tried, seconds: pace.whereInterval, words: pace.mapMinNewWords) {
                try await findWhere(upTo)
                tried = upTo
            }
            // Too little was said for a topic, but what was said still needs a place.
            if session.map.topics.isEmpty {
                let step = MapEditDTO(route: "new", new_topic_id: "t-talk", new_topic_label: session.language == .english ? "The discussion" : session.language[.discussion], from_line: 1)
                takeStep(step, from: 0, upTo: said.count, source: "import")
                try save()
            }
        }
    }

    private func findWhere(_ upTo: Int) async throws {
        let from = state.walked
        var start = upTo, words = 0
        while start > 0, words < Self.contextWords || start > max(0, from - 12) { start -= 1; words += counts[start] }
        let text = session.lines[start..<upTo].map { session.importFormat($0) + ($0.n <= from ? " (context)" : "") }.joined(separator: "\n")
        let input = PromptInput(intro: "Latest part of the discussion:", recentLines: (start > 0 ? "(earlier lines omitted)\n" : "") + text,
                                task: Prompts.mapWhereTask(previous: session.map, lastLine: upTo), cache: false)
        do {
            let (reply, call) = try await untilItWorks {
                try await session.importCall("where", line: upTo, as: MapEditDTO.self, system: Prompts.mapWhereSystem(outline: session.meta.outline),
                                             input: input, schema: Prompts.mapWhereSchema(reasoning: false), effort: .low, maxTokens: ReplyLimit.mapStep)
            }
            takeStep(reply, from: from, upTo: upTo, source: "where")
            try save()
            session.importLog(call, reply.route ?? "")
        } catch let e as LLMError where e.kind == .refusal {
            // Declined: the lines are taken to go on with the topic before them.
            takeStep(MapEditDTO(route: "continue", route_topic_id: session.map.activeTopic), from: from, upTo: upTo, source: "where")
            try save()
        }
    }

    /// Puts the new lines under their topic, as the live step does (`Session.findWhere`).
    private func takeStep(_ reply: MapEditDTO, from: Int, upTo: Int, source: String) {
        var reply = reply
        reply.from_line = reply.from_line.flatMap { $0 > from && $0 <= upTo ? $0 : nil }
        let old = session.map.activeTopic
        let next = session.map.applyingStep(reply, upTo: upTo).withoutDrawer()
        var start = from + 1
        if let old, old != next.activeTopic, let line = reply.from_line {
            state.topicLines[old, default: []] += Array(start..<line)
            start = line
        }
        session.importEdit(source, route: reply.route, from: start, upTo: upTo) { _ in next }
        // With no topic yet the lines belong nowhere: they are read again with the next ones.
        guard let topic = next.activeTopic else { return }
        state.topicLines[topic, default: []] += Array(start...upTo)
        state.walked = upTo
    }

    // MARK: 3. The points, topics side by side

    private func words(_ lines: [Int]) -> Int { lines.reduce(0) { $0 + counts[$1 - 1] } }

    private func readTopics() async throws {
        try await timing("points") {
            // The longest first: it takes as long as all the others together, so it shouldn't be the last to start.
            var left = state.topicLines.keys.filter { !state.topicsDone.contains($0) }
                .sorted { (words(state.topicLines[$0]!), $1) > (words(state.topicLines[$1]!), $0) }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for _ in 0..<min(Self.topicsAtOnce, left.count) {
                    let t = left.removeFirst()
                    group.addTask { try await self.finish(t) }
                }
                while try await group.next() != nil {
                    guard !left.isEmpty else { continue }
                    let t = left.removeFirst()
                    group.addTask { try await self.finish(t) }
                }
            }
        }
    }

    /// One topic: its talk from start to end, then a tidy.
    private func finish(_ topic: String) async throws {
        var size = Self.readWords
        while let part = nextPart(of: topic, size: size) {
            do {
                try await read(part, on: topic)
            } catch let e as LLMError where e.kind == .refusal {
                // Declined: find the lines it is about, so that only those are left out.
                if part.count > 1 { size = min(size, words(part)) / 2; continue }
                state.declined += part
                state.read[topic, default: 0] += 1
                try save()
            }
            size = Self.readWords
        }
        try await findMissing(topic)
        try await merge(topic)
        state.topicsDone.append(topic)
        try save()
    }

    /// The next lines of a topic to read together. A short rest goes with them.
    private func nextPart(of topic: String, size: Int) -> [Int]? {
        let left = (state.topicLines[topic] ?? []).dropFirst(state.read[topic] ?? 0)
        guard !left.isEmpty else { return nil }
        var part: [Int] = [], count = 0
        for n in left where part.isEmpty || count < size { part.append(n); count += counts[n - 1] }
        let rest = Array(left.dropFirst(part.count))
        return size == Self.readWords && words(rest) < size / 3 ? part + rest : part
    }

    private func read(_ part: [Int], on topic: String) async throws {
        var context: [Int] = []
        for n in (state.topicLines[topic] ?? []).prefix(state.read[topic] ?? 0).reversed() where words(context) < Self.contextWords { context.insert(n, at: 0) }
        let text = (context.map { session.importFormat(session.lines[$0 - 1]) + " (context)" } + part.map { session.importFormat(session.lines[$0 - 1]) })
            .joined(separator: "\n")
        let count = words(part), most = Session.newPoints(for: count, limit: pace.maxNewPoints + 1), last = part.last!
        let (answer, call) = try await untilItWorks {
            try await session.importCall("points", line: last, as: MapEditDTO.self, system: Prompts.mapPointsSystem(outline: session.meta.outline),
                                         input: .task(Prompts.mapPointsTask(map: session.map, topic: topic, lines: text, cards: [], newWords: count, maxNew: most)),
                                         schema: Prompts.mapPointsSchema, effort: .low, maxTokens: ReplyLimit.points)
        }
        // The question is for the whole discussion, which no single topic knows: the last pass asks it.
        var reply = answer
        let question = ArgumentMap.readable(reply.central_question)
        if ArgumentMap.validQuestion(question), words(state.topicLines[topic] ?? []) > state.questionLines {
            state.question = question
            state.questionLines = words(state.topicLines[topic] ?? [])
        }
        reply.central_question = nil
        var dropped: [MapDrop] = []
        let changed = session.importEdit("points:\(topic)", upTo: last) {
            $0.applyingPoints(reply, topic: topic, upTo: last, maxNew: most) { dropped.append($0) }.withoutDrawer()
        }
        state.read[topic, default: 0] += part.count
        try save()
        session.importLog(call, changed, dropped: dropped)
    }

    /// The points were read a part at a time, about one a minute, so a main one can be missing. One more look with the whole
    /// topic in view. The tidy after it folds what is there twice.
    private func findMissing(_ topic: String) async throws {
        let lines = state.topicLines[topic] ?? [], count = words(lines)
        guard !state.checked.contains(topic), count > Self.readWords else { return }
        let most = min(5, 2 + count / 700)
        let ask = """
            Every line above was read before, a part at a time, and the points in the topic came of it. This is the last look before the \
            topic is finished, so go through the talk from start to end and compare: which main position, disagreement or main reason \
            that someone argued is on none of the points, in any words? Add those, each with the line it was first said, and never more \
            than \(most). An example, a detail or a point that is there in other words is not missing. Often nothing is: then add nothing.
            """
        do {
            let text = lines.map { session.importFormat(session.lines[$0 - 1]) }.joined(separator: "\n")
            let (reply, call) = try await untilItWorks(needed: false) {
                try await session.importCall("missing", line: lines.last ?? said.count, as: MapEditDTO.self, system: Prompts.mapPointsSystem(outline: session.meta.outline),
                                             input: .task(Prompts.mapPointsTask(map: session.map, topic: topic, lines: text, cards: [], newWords: count, maxNew: most, ask: ask)),
                                             schema: Prompts.mapPointsSchema, effort: .medium, maxTokens: ReplyLimit.points)
            }
            var added = reply
            added.ops = reply.ops?.filter { $0.op == "add" }
            added.central_question = nil
            var dropped: [MapDrop] = []
            let changed = session.importEdit("missing:\(topic)", upTo: lines.last ?? said.count) {
                $0.applyingPoints(added, topic: topic, upTo: said.count, maxNew: most) { dropped.append($0) }.withoutDrawer()
            }
            session.importLog(call, changed, dropped: dropped)
        } catch is LLMError {}
        state.checked.append(topic)
        try save()
    }

    /// The live map's merger, once, with everything said on the topic in front of it.
    private func merge(_ topic: String) async throws {
        guard session.map.subtree(topic).count >= 3 else { return }
        let lines = state.topicLines[topic] ?? []
        let text = lines.map { session.importFormat(session.lines[$0 - 1]) }.joined(separator: "\n")
        let minutes = lines.reduce(0) { $0 + said[$1 - 1].end - said[$1 - 1].start } / 60
        let long = minutes < Self.longTopic ? "" : """


            This topic holds \(Int(minutes)) minutes of talk, too much for one. Before anything else, split off each subject in it that \
            was discussed for several minutes on its own (a war, a country, a policy), and keep here what belongs to none of them. The \
            size budget is for each of the topics that come of it, so don't fold a main position away to fit all of them in one.
            """
        do {
            let (reply, call) = try await untilItWorks(needed: false) {
                try await session.importCall("merge", line: lines.last ?? said.count, as: MapMergeDTO.self, system: Prompts.mapMergeSystem(outline: session.meta.outline),
                                             input: .task(Prompts.mapMergeTask(map: session.map, topic: topic, lines: text) + long),
                                             schema: Prompts.mapMergeSchema, effort: .medium, maxTokens: ReplyLimit.merge)
            }
            let changed = session.importEdit("merge:\(topic)", upTo: said.count) {
                $0.applyingMerge(reply, topic: topic, atLine: said.count, maxGaps: pace.gapsPerTopic).withoutDrawer()
            }
            session.importLog(call, changed)
        } catch is LLMError {}   // declined, or never a usable reply: the points are there, only not tidied
    }

    // MARK: 4. The last pass

    private func tidy() async throws {
        try await timing("tidy") {
            // A long talk can have more topics than one pass brings down to a glance.
            while state.tidyPasses == 0 || (state.tidyPasses < 3 && session.map.topics.count > ArgumentMap.maxTopics) {
                var shown = session.map.withoutDrawer()
                // The prompt says to leave a question alone, as live it is there by now. Here it has to be asked for.
                if !ArgumentMap.validQuestion(session.map.centralQuestion) { shown.centralQuestion = Self.askForQuestion }
                let before = session.map
                do {
                    let (reply, call) = try await untilItWorks(needed: false) {
                        try await session.importCall("tidy", line: said.count, as: MapTidyDTO.self, system: Prompts.mapTidySystem(outline: session.meta.outline),
                                                     input: .task(Prompts.mapTidyTask(map: shown)), schema: Prompts.mapTidySchema, effort: .medium,
                                                     // Room for every topic of a long recording at once: with 26 of them a live tidy's limit cut the reply off.
                                                     maxTokens: 4 * ReplyLimit.tidy)
                    }
                    session.importLog(call, session.importEdit("global", upTo: said.count) { $0.withoutDrawer().applying(reply) })
                } catch is LLMError {}
                state.tidyPasses += session.map == before ? 3 : 1   // nothing more to tidy
                try save()
            }
            session.importEdit("global", upTo: said.count) { m in
                var m = m
                if !ArgumentMap.validQuestion(m.centralQuestion), !state.question.isEmpty {
                    m.centralQuestion = state.question
                    if let i = m.nodes.firstIndex(where: { $0.type == .root }) { m.nodes[i].label = state.question }
                }
                if let t = m.activeTopic, m.topLevel(of: t) != t { m.activeTopic = m.reopenTopic(of: t) }
                return m
            }
            try save()
        }
    }

    // MARK: Claims worth checking, alongside

    /// Lists what is worth checking, as a live session on Quiet does. Nothing is looked up.
    private func listClaims() async throws {
        try await timing("claims") {
            while let upTo = try await nextStep(after: state.looked, seconds: Self.lookSeconds, words: Self.lookWords) {
                try await look(upTo)
            }
        }
    }

    private func look(_ upTo: Int) async throws {
        let new = session.lines[state.looked..<upTo], block = Session.stableBlockLines, cut = upTo / block * block
        let text = { (lines: ArraySlice<TranscriptLine>) in lines.map { self.session.importFormat($0) }.joined(separator: "\n") }
        let hedge = !session.language.doubtPhrases ? nil : new.last { Session.hedge.firstMatch(in: $0.text, range: NSRange($0.text.startIndex..., in: $0.text)) != nil }?.text
        do {
            let (reply, call) = try await untilItWorks(needed: false) {
                let task = Prompts.triageTask(newLines: text(new), cards: [], listed: session.claims.suffix(20).map(\.text), map: session.map, hedge: hedge)
                let input = PromptInput(intro: "Full transcript of the discussion so far:",
                                        stableBlocks: stride(from: 0, to: cut, by: block).map { text(session.lines[$0..<($0 + block)]) },
                                        recentLines: text(session.lines[cut..<upTo]), task: task)
                return try await session.importCall("triage", line: upTo, as: TriageDTO.self,
                                                    system: Prompts.triageSystem(outline: session.meta.outline, listing: true, date: session.talkDate),
                                                    input: input, schema: Prompts.triageSchema(listing: true), effort: .low, maxTokens: ReplyLimit.triage)
            }
            clock.set(session.lines[upTo - 1].at)
            var outcome = "nothing to check"
            if reply.check == true, let claim = reply.claim?.trimmingCharacters(in: .whitespacesAndNewlines), !claim.isEmpty {
                outcome = session.list(claim, label: reply.label, important: reply.priority == "high", atLine: upTo) ? "listed" : "listed before"
            }
            session.importLog(call, outcome)
        } catch is LLMError {}
        state.looked = upTo
        try save()
    }

    // MARK: How far it is

    private func update() {
        let topicsLeft = state.topicLines.keys.filter { !state.topicsDone.contains($0) }.count
        stage = state.finished ? .done : !state.transcribed ? .transcribing : state.walked < said.count ? .topics
            : topicsLeft > 0 ? .points : state.tidyPasses == 0 ? .tidying : .claims
        guard !state.finished else { progress = 1; secondsLeft = 0; return }
        // What each step usually takes (measured on a 36-minute debate), but the transcript goes by how it is going now.
        let length = state.seconds, working = Date().timeIntervalSince(transcribingSince)
        let toTranscribe = state.transcribed ? 0 : transcript > 0.03 ? working * (1 - transcript) / transcript : length * 0.06
        func left(after n: Int) -> Double { max(0, length - (n > 0 && n <= said.count ? said[n - 1].end : 0)) }
        let toWalk = max(toTranscribe, left(after: state.walked) / 22 * 1.5)
        let unread = state.transcribed && state.walked == said.count
            ? state.topicLines.map { words($0.value) - words(Array($0.value.prefix(state.read[$0.key] ?? 0))) }.max() ?? 0 : Int(length)
        let toRead = topicsLeft == 0 && toWalk == 0 ? 0 : Double(unread) / Double(Self.readWords) * 3 + 20
        let claims = max(toTranscribe, left(after: state.looked) / Self.lookSeconds * 3)
        let seconds = max(claims, toWalk + toRead + (state.tidyPasses == 0 ? 6 : 0))
        secondsLeft = seconds
        let worked = workedBefore + (task == nil ? 0 : Date().timeIntervalSince(startedAt))
        progress = max(progress, min(0.99, worked / max(1, worked + seconds)))
    }
}

extension ArgumentMap {
    /// Without the "Earlier topics" drawer, which keeps a live map small: an import works on every topic, and its last
    /// pass is there to group them.
    func withoutDrawer() -> ArgumentMap {
        guard let rootId, node(Self.earlierTopicsId) != nil else { return self }
        var m = self
        for i in m.nodes.indices where m.nodes[i].parent == Self.earlierTopicsId { m.nodes[i].parent = rootId }
        m.nodes.removeAll { $0.id == Self.earlierTopicsId }
        if m.currentNodeId == Self.earlierTopicsId { m.currentNodeId = m.activeTopic ?? "" }
        return m
    }
}
