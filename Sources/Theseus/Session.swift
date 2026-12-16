import Combine
import Foundation

/// One discussion: transcript in, research cards and an argument map out.
/// Persisted under ~/Documents/Theseus Sessions/<id>/ so it survives pauses, quits and crashes.
@MainActor
final class Session: ObservableObject {
    @Published var meta: SessionMeta
    @Published private(set) var lines: [TranscriptLine] = []
    @Published private(set) var cards: [Card] = []
    @Published private(set) var map = ArgumentMap()

    // Status, shown in the toolbar so a stalled assistant is obvious right away.
    @Published private(set) var researchState: WorkState = .idle
    @Published private(set) var answerState: WorkState = .idle
    @Published private(set) var mapState: WorkState = .idle
    @Published private(set) var lastOkAt: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var lastErrorAt: Date?
    @Published private(set) var usage = Usage()
    @Published private(set) var askArmedUntil: Date?
    @Published private(set) var pendingQuestions: [String] = []

    let dir: URL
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

    // Tunables
    private let mapMinInterval: TimeInterval = 25
    private let mapMinNewWords = 15
    private let askWindow: TimeInterval = 12
    private var model: String { UserDefaults.standard.string(forKey: "model") ?? ClaudeClient.defaultModel }
    private var proactiveCardLifetime: Double {
        let v = UserDefaults.standard.double(forKey: "proactiveCardLifetime")
        return v > 0 ? v : 90
    }

    // "Hey Theseus" plus common speech-recognition mishearings.
    private static let wake = try! NSRegularExpression(
        pattern: #"\b(?:hey|hi|okay|ok)[\s,]+(?:theseus|thesis|theseas|thesus|theseous|the seus|these us|thesius)\b[\s,.:!?-]*(.*)$"#,
        options: [.caseInsensitive])
    // A speaker signalling they're unsure: triggers an immediate check.
    private static let hedge = try! NSRegularExpression(
        pattern: #"(don'?t quote me|not (?:a hundred|100) percent sure|i'?m not (?:sure|certain)|if i remember (?:right|correctly)|correct me if i'?m wrong|i think it was|i forget (?:what|the)|something like \d|was it \d|i could be wrong)"#,
        options: [.caseInsensitive])

    static var root: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Theseus Sessions", isDirectory: true)
    }

    // MARK: Create / open / list

    init(meta: SessionMeta) {
        self.meta = meta
        dir = Self.root.appendingPathComponent(meta.id, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
    }

    static func create(title: String = "") -> Session {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let id = f.string(from: Date())
        let s = Session(meta: SessionMeta(id: id, title: title.isEmpty ? "Discussion \(id)" : title,
                                          createdAt: Date(), outline: "", proactivity: .balanced))
        s.saveMeta()
        return s
    }

    static func open(id: String) -> Session? {
        let dir = root.appendingPathComponent(id, isDirectory: true)
        guard let meta = Files.readJSON(dir.appendingPathComponent("meta.json"), as: SessionMeta.self) else { return nil }
        let s = Session(meta: meta)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let text = try? String(contentsOf: dir.appendingPathComponent("transcript.jsonl"), encoding: .utf8) {
            // A half-written last line after a crash is simply skipped.
            s.lines = text.split(separator: "\n").compactMap { try? decoder.decode(TranscriptLine.self, from: Data($0.utf8)) }
        }
        s.cards = Files.readJSON(dir.appendingPathComponent("cards.json"), as: [Card].self) ?? []
        s.map = Files.readJSON(dir.appendingPathComponent("map.json"), as: ArgumentMap.self) ?? ArgumentMap()
        s.lastResearchLine = s.lines.count
        s.lastMapLine = s.lines.count
        return s
    }

    static func list() -> [SessionMeta] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { Files.readJSON($0.appendingPathComponent("meta.json"), as: SessionMeta.self) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func close() {
        timer?.invalidate()
        timer = nil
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

    /// Hotkey: the next utterance is a question for Theseus.
    func armQuestion() {
        askArmedUntil = Date().addingTimeInterval(askWindow)
    }

    /// A finished utterance from speech recognition, a replay, or typing.
    /// `forceAsk`: the whole text is a question for Theseus (typed into the Ask box).
    func addUtterance(_ raw: String, source: LineSource, forceAsk: Bool = false) {
        let text = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !text.isEmpty else { return }

        var question: String?
        var isAsk = false
        let range = NSRange(text.startIndex..., in: text)
        if forceAsk {
            question = text
            isAsk = true
        } else if let m = Self.wake.firstMatch(in: text, range: range), let r = Range(m.range(at: 1), in: text) {
            isAsk = true
            let rest = String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            if rest.wordCount >= 3 { question = rest } else { armQuestion() }   // "Hey Theseus" … pause … question
        } else if let until = askArmedUntil, Date() < until {
            question = text
            isAsk = true
            askArmedUntil = nil
        }

        let line = TranscriptLine(n: lines.count + 1, at: Date(), text: text, source: source, ask: isAsk)
        lines.append(line)
        Files.appendLine(line, to: dir.appendingPathComponent("transcript.jsonl"))

        if let question {
            ask(question)
        } else if !isAsk, Self.hedge.firstMatch(in: text, range: range) != nil {
            pendingHedge = text
        }
    }

    // MARK: Scheduler

    private func tick() {
        let now = Date()
        expireOldCards(now)
        if let until = askArmedUntil, now >= until { askArmedUntil = nil }
        guard now >= backoffUntil else { return }

        if let pacing = meta.proactivity.pacing, !researchInFlight {
            let newWords = wordsSince(lastResearchLine)
            let hedgeReady = pendingHedge != nil && now.timeIntervalSince(lastResearchAt) > 10
            if hedgeReady || (newWords >= pacing.minWords && now.timeIntervalSince(lastResearchAt) >= pacing.cooldown) {
                Task { await self.proactive() }
            }
        }

        if !mapInFlight, now.timeIntervalSince(lastMapAt) >= mapMinInterval {
            if wordsSince(lastMapLine) >= mapMinNewWords || (mapDirty && !lines.isEmpty) {
                Task { await self.updateMap() }
            }
        }
    }

    private func wordsSince(_ index: Int) -> Int {
        guard index < lines.count else { return 0 }
        return lines[index...].filter { !$0.ask }.reduce(0) { $0 + $1.text.wordCount }
    }

    private func expireOldCards(_ now: Date) {
        var changed = false
        for i in cards.indices where cards[i].origin == .proactive && !cards[i].pinned && !cards[i].dismissed {
            if now.timeIntervalSince(cards[i].createdAt) > proactiveCardLifetime {
                cards[i].dismissed = true
                changed = true
            }
        }
        if changed { saveCards() }
    }

    // MARK: Claude calls

    private var client: ClaudeClient { ClaudeClient(model: model.isEmpty ? ClaudeClient.defaultModel : model) }

    /// Transcript as content blocks. Older lines go in a block marked for prompt caching;
    /// it changes only every 40 lines, so most calls read it from the cache.
    private func transcriptBlocks(_ intro: String) -> [[String: Any]] {
        let cut = (lines.count / 40) * 40
        let fmt: (ArraySlice<TranscriptLine>) -> String = { slice in slice.map { self.format($0) }.joined(separator: "\n") }
        if cut > 0 {
            return [
                ["type": "text", "text": "\(intro)\n<transcript>\n\(fmt(lines[0..<cut]))", "cache_control": ["type": "ephemeral"]] as [String: Any],
                ["type": "text", "text": "\(fmt(lines[cut...]))\n</transcript>"],
            ]
        }
        let body = lines.isEmpty ? "(nothing said yet)" : fmt(lines[...])
        return [["type": "text", "text": "\(intro)\n<transcript>\n\(body)\n</transcript>"]]
    }

    private func format(_ l: TranscriptLine) -> String {
        let secs = max(0, Int(l.at.timeIntervalSince(meta.createdAt)))
        let ts = String(format: "%d:%02d:%02d", secs / 3600, (secs % 3600) / 60, secs % 60)
        return "L\(l.n) [\(ts)]\(l.ask ? " (asked Theseus)" : "") \(l.text)"
    }

    private func proactive() async {
        guard meta.proactivity != .off, !researchInFlight else { return }
        researchInFlight = true
        defer { researchInFlight = false }
        let hedge = pendingHedge
        pendingHedge = nil
        let from = lastResearchLine
        lastResearchLine = lines.count
        lastResearchAt = Date()
        researchState = .working

        let newLines = lines.count > from ? lines[from...].map { format($0) }.joined(separator: "\n") : "(nothing new)"
        let task = Prompts.proactiveTask(proactivity: meta.proactivity, newLines: newLines, cards: cards, map: map, hedge: hedge)
        do {
            let res = try await client.research(
                system: Prompts.researchSystem(outline: meta.outline),
                userBlocks: transcriptBlocks("Full transcript of the discussion so far:") + [["type": "text", "text": task]],
                tools: [Prompts.webSearchTool(maxUses: 3), Prompts.showCardsTool],
                effort: .low)
            usage = usage + res.usage
            for card in makeCards(res, origin: .proactive, question: nil).prefix(1) { add(card) }
            succeeded { researchState = .idle }
        } catch {
            failed(error) { researchState = .error }
        }
    }

    /// A direct question (typed, hotkey, or "Hey Theseus …"). Runs alongside proactive work.
    func ask(_ question: String) {
        pendingQuestions.append(question)
        answerState = .working
        Task {
            defer {
                if let i = pendingQuestions.firstIndex(of: question) { pendingQuestions.remove(at: i) }
            }
            do {
                let res = try await client.research(
                    system: Prompts.researchSystem(outline: meta.outline),
                    userBlocks: transcriptBlocks("Full transcript of the discussion so far:")
                        + [["type": "text", "text": Prompts.directTask(question: question, cards: cards, map: map)]],
                    tools: [Prompts.webSearchTool(maxUses: 5), Prompts.showCardsTool],
                    effort: .medium)
                usage = usage + res.usage
                let made = makeCards(res, origin: .direct, question: question).prefix(2)
                if made.isEmpty {
                    add(Card(id: Self.newId(), createdAt: Date(), origin: .direct, question: question, kind: .answer,
                             about: question, headline: "No reliable answer found",
                             detail: "Theseus searched but couldn't find a trustworthy answer.",
                             verdict: .unclear, confidence: .low, sources: []))
                } else {
                    made.forEach { add($0) }
                }
                succeeded { answerState = pendingQuestions.count > 1 ? .working : .idle }
            } catch {
                failed(error) { answerState = .error }
            }
        }
    }

    private func updateMap() async {
        guard !mapInFlight else { return }
        mapInFlight = true
        defer { mapInFlight = false }
        mapDirty = false
        lastMapAt = Date()
        let upTo = lines.count
        mapState = .working
        do {
            let (data, u) = try await client.structured(
                system: Prompts.mapSystem(outline: meta.outline),
                userBlocks: transcriptBlocks("Transcript of the discussion:")
                    + [["type": "text", "text": Prompts.mapTask(previous: map, cards: cards, lastLine: upTo)]],
                schema: Prompts.mapSchema,
                effort: .medium)
            usage = usage + u
            guard let dto = try? JSONDecoder().decode(MapDTO.self, from: data) else {
                throw ClaudeClient.ClaudeError(kind: .format, message: "The argument map came back as invalid JSON.")
            }
            map = ArgumentMap.sanitized(dto, knownCardIds: Set(cards.map(\.id)))
            lastMapLine = upTo
            Files.writeJSON(map, to: dir.appendingPathComponent("map.json"))
            succeeded { mapState = .idle }
        } catch {
            failed(error) { mapState = .error }
        }
    }

    // MARK: Cards

    private func makeCards(_ res: ClaudeClient.ResearchResult, origin: CardOrigin, question: String?) -> [Card] {
        guard let data = res.toolInput, let dto = try? JSONDecoder().decode(CardsDTO.self, from: data) else { return [] }
        return (dto.cards ?? []).compactMap { (c: CardsDTO.CardDTO) -> Card? in
            guard let headline = c.headline?.trimmingCharacters(in: .whitespacesAndNewlines), !headline.isEmpty else { return nil }
            let sources: [CardSource] = (c.sources ?? []).compactMap { (s: CardsDTO.CardDTO.SourceDTO) -> CardSource? in
                guard let url = s.url, url.hasPrefix("http") else { return nil }
                let title = (s.title ?? "").isEmpty ? hostName(url) : s.title!
                return CardSource(title: title, url: url, fromSearch: res.searchedURLs[ClaudeClient.normalizeURL(url)] != nil)
            }.prefix(3).map { $0 }
            var confidence = Confidence(rawValue: c.confidence ?? "") ?? .low
            // A card with no source from a real search this turn can't be shown as confident.
            if !sources.contains(where: \.fromSearch) { confidence = .low }
            let nodeId = (c.map_node_id ?? "").trimmingCharacters(in: .whitespaces)
            return Card(id: Self.newId(), createdAt: Date(), origin: origin, question: question,
                        kind: CardKind(rawValue: c.kind ?? "") ?? (origin == .direct ? .answer : .factCheck),
                        about: c.about ?? "", headline: headline, detail: c.detail ?? "",
                        verdict: Verdict(rawValue: c.verdict ?? "") ?? .unclear,
                        confidence: confidence, sources: sources,
                        mapNodeId: nodeId.isEmpty ? nil : nodeId)
        }
    }

    private func add(_ card: Card) {
        cards.append(card)
        saveCards()
        // Link the evidence into the map right away; the next map refresh keeps it.
        if let nodeId = card.mapNodeId, let i = map.nodes.firstIndex(where: { $0.id == nodeId }) {
            switch card.verdict {
            case .supported: map.nodes[i].evidence = .supported
            case .disputed: map.nodes[i].evidence = .disputed
            case .mixed: map.nodes[i].evidence = .mixed
            default: break
            }
            map.nodes[i].cardId = card.id
            Files.writeJSON(map, to: dir.appendingPathComponent("map.json"))
        }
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

    func card(_ id: String) -> Card? { cards.first { $0.id == id } }

    // MARK: Status / persistence

    private func succeeded(_ update: () -> Void) {
        update()
        lastOkAt = Date()
    }

    private func failed(_ error: Error, _ update: () -> Void) {
        update()
        let e = error as? ClaudeClient.ClaudeError
        lastError = e?.message ?? error.localizedDescription
        lastErrorAt = Date()
        NSLog("[Theseus] %@", lastError ?? "")
        switch e?.kind {
        case .rateLimit: backoffUntil = Date().addingTimeInterval(30)
        case .auth, .noCredentials: backoffUntil = Date().addingTimeInterval(60)
        default: break
        }
    }

    private func saveMeta() { Files.writeJSON(meta, to: dir.appendingPathComponent("meta.json")) }
    private func saveCards() { Files.writeJSON(cards, to: dir.appendingPathComponent("cards.json")) }
    private static func newId() -> String { "card-" + UUID().uuidString.prefix(8).lowercased() }
}
