import Combine
import Foundation

// Asking about a project's earlier sessions. The cheap model reads the index and names the topics and lines that matter;
// the research model answers from those lines alone; code checks that every line quoted is really there.

/// Where to look: what the cheap model picked from the index.
struct RecallPick: Equatable {
    var entry: ProjectIndex.Entry
    var topic: ProjectIndex.Topic
    var lines: [Int]
}

/// What was opened from the earlier sessions for one question.
struct Recall {
    struct Passage {
        /// The session's letter in the prompt: its line 14 is "B14".
        var letter: String
        var entry: ProjectIndex.Entry
        var topics: [ProjectIndex.Topic]
        /// The lines the model gets, in order.
        var given: [TranscriptLine]
        /// Talk time up to each of them, by line number.
        var seconds: [Int: Double]
        var names: [String: String]
        /// The language it was held in.
        var language: SessionLanguage
    }
    var passages: [Passage]
    /// The question is about earlier sessions, so finding nothing is an answer too.
    var aboutEarlier: Bool
    /// How many sessions were looked through.
    var searched: Int
    /// "Part of Ep 9 couldn't be read, so it could be there.": what keeps "it never came up" from being claimed.
    var unread: String?
    /// What the answer is written in: the session's language, or the question's on a project's page.
    var language: SessionLanguage = .english

    static let maxPicks = 6, maxWords = 3000, maxWordsPerPick = 900
    static let maxMoments = 4

    /// Reads the picked topics from the sessions on disk. A session that can't be read any more is left out.
    static func open(_ picks: [RecallPick], aboutEarlier: Bool, from index: ProjectIndex, in library: URL, language: SessionLanguage = .english,
                     words: Int? = nil) -> Recall {
        let budget = words ?? min(maxWordsPerPick, maxWords / max(1, picks.count))
        var passages: [Passage] = []
        for entry in picks.map(\.entry).reduce(into: [ProjectIndex.Entry](), { if !$0.contains($1) { $0.append($1) } }) {
            guard let file = try? SessionFile(dir: library.appendingPathComponent(entry.folder)) else { continue }
            let mine = picks.filter { $0.entry == entry }
            var keep = Set<Int>()
            for p in mine {
                // The map may have changed since the index was read: the point's line now, if it is still there.
                let points = p.topic.points.map { file.map.nodeEver($0.node)?.firstLine ?? $0.line }
                keep.formUnion(window(around: p.lines + [p.topic.line] + points, in: file.lines, words: budget))
            }
            // From the start of the session, as the transcript shows it, but without the breaks.
            let lead = file.lines.first.map { $0.at.timeIntervalSince(file.meta.createdAt) } ?? 0
            var seconds: [Int: Double] = [:], total = (0...Session.longestPause).contains(lead) ? lead : 0
            for (i, l) in file.lines.enumerated() {
                if i > 0 { total += Session.talkTime([file.lines[i - 1], l]) }
                if keep.contains(l.n) { seconds[l.n] = total }
            }
            passages.append(Passage(letter: letter(passages.count), entry: entry, topics: mine.map(\.topic),
                                    given: file.lines.filter { keep.contains($0.n) }, seconds: seconds, names: file.meta.speakerNames ?? [:],
                                    language: .saved(file.meta.language)))
        }
        return Recall(passages: passages.filter { !$0.given.isEmpty }, aboutEarlier: aboutEarlier,
                      searched: index.entries.count, unread: unread(in: index, language: language), language: language)
    }

    static func unread(in index: ProjectIndex, language: SessionLanguage = .english) -> String? {
        let names = index.entries.filter { $0.unread != nil }.map { Moment.name(title: $0.title, date: $0.date, in: language) }
        guard !names.isEmpty else { return nil }
        let some = names.prefix(3).joined(separator: language[.comma])
        return language.text(.partUnread, names.count > 3 ? language.text(.andMore, some, names.count - 3) : some)
    }

    /// The lines around each place, the first places first, until the words run out. What follows a point matters more
    /// than what came before it.
    static func window(around places: [Int], in lines: [TranscriptLine], words limit: Int) -> Set<Int> {
        let said = Dictionary(lines.filter { !$0.ask }.map { ($0.n, $0.text.wordCount) }, uniquingKeysWith: { a, _ in a })
        var keep = Set<Int>(), used = 0
        for place in places where place > 0 {
            for n in [place] + [1, 2, -1, 3, 4, -2, 5, 6, 7].map({ place + $0 }) {
                guard let words = said[n], !keep.contains(n) else { continue }
                if used + words > limit { return keep }
                keep.insert(n)
                used += words
            }
        }
        return keep
    }

    static func letter(_ i: Int) -> String {
        let a = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
        return i < 26 ? a[i] : a[(i / 26 - 1) % 26] + a[i % 26]
    }

    /// The passages as the model reads them.
    var prompt: String { prompt(ids: false) }
    /// With the topics' ids, for a reply that names them.
    var promptWithIds: String { prompt(ids: true) }

    private func prompt(ids: Bool) -> String {
        passages.map { p in
            var s = "<conversation id=\"\(p.letter)\" title=\"\(p.entry.title)\" date=\"\(Prompts.day(p.entry.date))\">\n"
            for t in p.topics { s += "Topic\(ids ? " \(t.id)" : ""): \(t.label)\(t.summary.isEmpty ? "" : ". \(t.summary)")\n" }
            var last: Int?
            for l in p.given {
                if let last, l.n > last + 1 { s += "…\n" }
                last = l.n
                let who = l.speaker.map { " \(p.names[$0] ?? $0):" } ?? ""
                s += "\(p.letter)\(l.n)\(who) \(l.text)\n"
            }
            return s + "</conversation>"
        }.joined(separator: "\n\n")
    }

    /// The place a card quotes, or nil when those words aren't in the lines the model was given. The line comes from
    /// where the words are, not from the model.
    func moment(ref: String, quote: String) -> Moment? {
        let ref = ref.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let letter = String(ref.prefix { $0.isLetter }).uppercased()
        guard let p = passages.first(where: { $0.letter == letter }),
              let n = ReasoningRules.find(quote, near: Int(ref.dropFirst(letter.count)), in: p.given),
              let line = p.given.first(where: { $0.n == n }) else { return nil }
        let name = line.speaker.map { p.names[$0] ?? $0 }.flatMap { Session.detectedSpeaker($0) == nil ? $0 : nil }
        return Moment(session: p.entry.session, line: n, seconds: p.seconds[n] ?? 0, speaker: name,
                      quote: quote.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'「」『』 ")), title: p.entry.title, date: p.entry.date)
    }

    /// The places that hold up, once each, at most `maxMoments`.
    func moments(_ quoted: [(ref: String, quote: String)]) -> [Moment] {
        var out: [Moment] = []
        for q in quoted {
            if let m = moment(ref: q.ref, quote: q.quote), !out.contains(where: { $0.id == m.id }) { out.append(m) }
        }
        return Array(out.prefix(Self.maxMoments))
    }
}

struct RecallPicksDTO: Decodable {
    struct Pick: Decodable { var conversation: String?; var topic: String?; var lines: [Int]? }
    var about_earlier: Bool?
    var picks: [Pick]?
}

struct RecallAnswerDTO: Decodable {
    struct Quoted: Decodable { var ref: String?; var quote: String? }
    var found: Bool?
    var headline: String?
    var detail: String?
    var moments: [Quoted]?
}

extension Project {
    /// The index as it may be looked through: without what is kept out, and without the session being asked in.
    /// `unread`: with the stretches that aren't on a map.
    func searchable(_ index: ProjectIndex, except session: String? = nil, unread: Bool = true) -> ProjectIndex {
        let out = keptOut ?? []
        var index = index
        index.entries.removeAll { e in e.session == session || out.contains { $0.session == e.session && $0.topic == nil } }
        index.entries = index.entries.map { e in
            var e = e
            let left = Set(out.filter { $0.session == e.session }.compactMap(\.topic))
            e.topics.removeAll { left.contains($0.id) }
            if unread { e.topics = (e.topics + (e.unread ?? [])).sorted { $0.line < $1.line } }
            return e
        }
        index.entries.removeAll(where: \.topics.isEmpty)
        return index
    }

    /// The cheap model's picks as they are in the index: anything it made up is dropped.
    static func picks(_ dto: RecallPicksDTO, in index: ProjectIndex) -> [RecallPick] {
        var out: [RecallPick] = []
        for p in dto.picks ?? [] {
            guard let i = index.entries.indices.first(where: { Recall.letter($0) == p.conversation?.uppercased() }),
                  let t = index.entries[i].topics.first(where: { $0.id == p.topic }),
                  !out.contains(where: { $0.entry.session == index.entries[i].session && $0.topic.id == t.id }) else { continue }
            let last = index.entries[i].topics.flatMap(\.points).map(\.line).max() ?? t.line
            out.append(RecallPick(entry: index.entries[i], topic: t, lines: (p.lines ?? []).filter { $0 > 0 && $0 <= last }))
        }
        return Array(out.prefix(Recall.maxPicks))
    }

    /// One call to the cheap model: which topics of `index` bear on the question.
    func choose(_ question: String, now: String = "", index: ProjectIndex, language: SessionLanguage, client: ClaudeClient) async throws -> (RecallPicksDTO, Usage, String) {
        let (data, usage, model) = try await client.structured(
            system: Prompts.inLanguage(Prompts.recallSystem, language), input: .task(Prompts.recallTask(question: question, now: now, index: index)),
            schema: Prompts.recallSchema, effort: .low, maxTokens: ReplyLimit.recall)
        guard let dto = try? JSONDecoder().decode(RecallPicksDTO.self, from: data) else {
            throw LLMError(kind: .format, message: "The lookup came back as invalid JSON.", usage: usage, model: model)
        }
        return (dto, usage, model)
    }

    /// One call to the research model: the answer, from the passages alone.
    /// `mention`: what was just said, when nobody asked but someone referred to an earlier session.
    func answer(_ question: String, mention: String? = nil, from recall: Recall, client: ClaudeClient) async throws -> (RecallAnswerDTO, Usage, String) {
        let (data, usage, model) = try await client.structured(
            system: Prompts.inLanguage(Prompts.memorySystem, recall.language), input: .task(Prompts.memoryTask(question: question, mention: mention, recall: recall)),
            schema: Prompts.memorySchema, effort: .low, maxTokens: ReplyLimit.memory, fallback: false)
        guard let dto = try? JSONDecoder().decode(RecallAnswerDTO.self, from: data) else {
            throw LLMError(kind: .format, message: "The answer came back as invalid JSON.", usage: usage, model: model)
        }
        return (dto, usage, model)
    }

    /// The card for an answer, with the same rule as everywhere: nothing is shown as sure that code couldn't check. An
    /// answer none of whose quotes are in the transcript says that it wasn't found.
    func card(_ dto: RecallAnswerDTO, recall: Recall, question: String?, about: String, at now: Date) -> Card {
        let moments = recall.moments((dto.moments ?? []).map { ($0.ref ?? "", $0.quote ?? "") })
        let headline = (dto.headline ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !headline.isEmpty, dto.found != true || !moments.isEmpty else {
            return notFound(question: question, about: about, recall: recall, at: now)
        }
        let detail = (dto.detail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return Card(id: "card-" + UUID().uuidString.prefix(8).lowercased(), createdAt: now, origin: question == nil ? .proactive : .direct,
                    question: question, kind: .answer, about: about, headline: headline,
                    detail: dto.found == true ? detail : Words.join([detail, recall.unread ?? ""]), verdict: .na,
                    confidence: dto.found == true ? .high : .medium, sources: [], moments: moments)
    }

    /// The index has nothing on it. It holds topics and main points, so a passing remark can be missed, and the card says so.
    func notFound(question: String?, about: String, recall: Recall, at now: Date) -> Card {
        let l = recall.language
        let all = podcast ? l.count(recall.searched, .oneEpisode, .severalEpisodes) : l.count(recall.searched, .oneConversation, .severalConversations)
        return Card(id: "card-" + UUID().uuidString.prefix(8).lowercased(), createdAt: now, origin: question == nil ? .proactive : .direct,
                    question: question, kind: .answer, about: about,
                    headline: l[recall.unread != nil ? .notFoundUnread : podcast ? .notInEpisodes : .notInConversations],
                    detail: Words.join(l.text(.notAmongTopics, all), recall.unread ?? l[.couldBeMissed]),
                    verdict: .na, confidence: .medium, sources: [], moments: [])
    }
}

/// The questions asked on a project's page and their answers, kept in the project's folder.
@MainActor
final class ProjectAnswers: ObservableObject {
    /// Its name and kind can be edited while a question is running; its id stays.
    var project: Project
    @Published private(set) var answers: [Card]
    @Published private(set) var pending: [String] = []
    private let config: EngineConfig?

    /// `config`: fixed settings (CLI, tests); nil reads Settings on every question (app).
    init(_ project: Project, config: EngineConfig? = nil) {
        self.project = project
        self.config = config
        let file = project.dir.appendingPathComponent("answers.json")
        let saved = Files.readJSON(file, as: [Card].self)
        // One that can't be read is set aside, or the next question would overwrite it.
        if saved == nil, FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("\(Int(Date().timeIntervalSince1970)).bad"))
        }
        answers = saved ?? []
    }

    /// Answers from the project's sessions alone, without a web search. What it comes to is on the page either way.
    @discardableResult
    func ask(_ question: String, library: [SessionSummary]? = nil) async -> Card {
        pending.append(question)
        defer { if let i = pending.firstIndex(of: question) { pending.remove(at: i) } }
        let started = Date(), cfg = config ?? .fromDefaults(), language = SessionLanguage.of(question)
        var card: Card
        do {
            let index = project.searchable(project.sync(with: library ?? SessionSummary.all(in: Session.root)))
            var picks: [RecallPick] = []
            if !index.entries.isEmpty {
                let dto = try await project.timed("lookup", cfg.map()) { try await self.project.choose(question, index: index, language: language, client: $0) }
                picks = Project.picks(dto, in: index)
            }
            let recall = Recall.open(picks, aboutEarlier: true, from: index, in: Session.root, language: language)
            if recall.passages.isEmpty {
                card = project.notFound(question: question, about: question, recall: recall, at: Date())
            } else {
                let dto = try await project.timed("ask", cfg.research()) { try await self.project.answer(question, from: recall, client: $0) }
                card = project.card(dto, recall: recall, question: question, about: question, at: Date())
            }
        } catch {
            card = Session.noAnswerCard(question: question, finished: false, searched: false, at: Date(), failure: (error as? LLMError)?.kind)
        }
        card.latency = Date().timeIntervalSince(started)
        answers.append(card)
        save()
        return card
    }

    func remove(_ id: String) {
        answers.removeAll { $0.id == id }
        save()
    }

    private func save() {
        // Its folder was moved to the Trash while a question was running: don't bring it back.
        guard Project.find(project.id) != nil else { return }
        Files.writeJSON(answers, to: project.dir.appendingPathComponent("answers.json"))
    }
}

extension Project {
    /// What questions about it have cost. Connecting a session is counted with that session.
    var cost: Double { usage.values.reduce(0) { $0 + $1.cost } }
    private var usage: [String: Usage] { Files.readJSON(dir.appendingPathComponent("usage.json"), as: [String: Usage].self) ?? [:] }

    /// Makes a model call for the project, times it, and adds it to the project's call log, and to its cost or
    /// that of the session in a folder.
    @MainActor
    func timed<T>(_ step: String, _ client: ClaudeClient, session: URL? = nil, _ body: (ClaudeClient) async throws -> (T, Usage, String)) async throws -> T {
        var call = CallRecord(step: step, line: 0, startedAt: Date(), requestModel: client.model)
        func done(_ u: Usage?, _ model: String?, _ outcome: String) {
            call.seconds = Date().timeIntervalSince(call.startedAt)
            call.outcome = outcome
            guard Project.find(id) != nil else { return }
            if let u, let model {
                call.usage = u
                call.responseModel = model
                if let session { Session.add(u, model: model, at: session) } else {
                    var all = usage
                    all[model] = (all[model] ?? Usage()) + u
                    Files.writeJSON(all, to: dir.appendingPathComponent("usage.json"))
                }
            }
            Files.appendLine(call, to: dir.appendingPathComponent("calls.jsonl"))
        }
        do {
            let (value, u, model) = try await body(client)
            done(u, model, "answered")
            return value
        } catch {
            let e = error as? LLMError
            call.errorType = e?.kind.rawValue ?? "_OTHER"
            call.errorMessage = error.localizedDescription
            done(e?.usage, e?.model, "failed")
            throw error
        }
    }
}

// MARK: - Prompts

extension Prompts {
    static func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMMM d, yyyy"
        return f.string(from: date)
    }

    // The cheap model: where to look

    static let recallSystem = """
You find where a subject came up in a group's earlier conversations. You get an index of them: each has a letter, a title, a date and who spoke, then its topics (id, label, summary) and each topic's main points with their line number. You don't see the transcripts. Someone else opens the topics you name and answers from the lines there.

- about_earlier: true when the question asks about what was said in earlier conversations: "what did we say about…", "did Ben ever…", "which episode was it…", "has this come up before", or what someone in the group thinks, when the conversation going on now doesn't already show it. false for a question about the world, about a term, or about what was just said in the conversation going on now.
- picks: the topics to open, the most useful first, at most \(Recall.maxPicks). conversation: its letter. topic: the topic's id. lines: up to 4 line numbers from that topic's points, those closest to what is asked. When the question names an episode, a date or a person, that narrows it down. When it asks how something developed, or for every time it came up, pick from each conversation where it did.
Pick a topic only when it is about what is asked, or its points show that it came up there. A topic that merely shares a word or a broad theme doesn't count. The index is short and leaves out many names and details: when a topic is on the very subject asked about, pick it even though the person or the detail in the question isn't mentioned, and leave it to whoever reads the lines. A topic labelled "Not summarised" is a stretch nobody has summed up: pick it when how it starts, or the topic just before it, is on the subject. No picks when nothing fits, and none when about_earlier is false.

The index was made from speech recognition, so a name may be spelled differently from the question.
"""

    static func recallIndex(_ index: ProjectIndex) -> String {
        var s = ""
        for (i, e) in index.entries.enumerated() {
            s += "\(Recall.letter(i)): \(e.title) (\(day(e.date)))\(e.people.isEmpty ? "" : ", with \(e.people.prefix(6).joined(separator: ", "))")\n"
            for t in e.topics {
                s += "- \(t.id), from line \(t.line): \(t.label)\(t.summary.isEmpty ? "" : ". \(t.summary)")\n"
                for p in t.points { s += "  - \(p.line): \(p.label)\n" }
                if let names = t.names { s += "  - also mentions \(names.joined(separator: ", "))\n" }
            }
        }
        return s
    }

    static func recallTask(question: String, now: String, index: ProjectIndex) -> String {
        var s = "<index>\n\(recallIndex(index))</index>\n\n"
        if !now.isEmpty { s += "<conversation_going_on_now>\n\(now)\n</conversation_going_on_now>\n\n" }
        return s + "Question: \"\(question)\""
    }

    static let recallSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["about_earlier", "picks"],
        "properties": [
            "about_earlier": ["type": "boolean"],
            "picks": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["conversation", "topic", "lines"],
                    "properties": ["conversation": ["type": "string"], "topic": ["type": "string"],
                                   "lines": ["type": "array", "items": ["type": "integer"]] as [String: Any]] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
        ] as [String: Any],
    ]

    // The research model: the answer, from the passages

    /// What holds for every answer that rests on earlier conversations.
    private static let memoryRules = """
- Only these lines count as what was said. Don't fill in what they leave out, and don't correct or check it.
- Say who said it only when the line has their name. "Speaker 1" in one conversation isn't the same person as "Speaker 1" in another: write "someone" instead.
- Say which conversation it was in the words people use: "in Episode 2", or by its date when its title has no number.
- Never write a line's id (such as B14) in the headline or the detail: people can't see them.
- The lines come from speech recognition: read through misheard words.
"""

    static let memorySystem = """
You answer from what was said in a group's earlier conversations. You get passages of their transcripts. Each line starts with its id, such as B14 (line 14 of conversation B), then who said it. "…" marks skipped lines. Your answer is a card that people read in a few seconds.

\(memoryRules)
- found: true when the lines answer the question, also when only in part. false when they don't: the subject never came up in them, or only something near it did.
- headline: at most 12 words, the answer itself: "Ben thought rent caps backfire, Ana didn't". When found is false, say plainly that it didn't come up.
- detail: at most 50 words. Who said what in which conversation, in the order it happened. When they disagreed, or someone said something else later, say so. When found is false: the nearest thing that did come up, if there is one.
- moments: the 1 to 4 lines the answer rests on, the most important first. ref: the line's id. quote: words copied exactly from that line, 4 to 25 of them, "…" where you skip some. Every claim in the headline and the detail needs one. Empty when nothing near it came up.
"""

    /// A project may hold sessions in different languages. Nothing to say when they are all in the answer's.
    private static func otherLanguages(_ recall: Recall) -> String {
        guard recall.passages.contains(where: { $0.language != recall.language }) else { return "" }
        return "\nSome of these conversations were held in another language. Write the headline and the detail in \(recall.language.writtenAs ?? recall.language.name), and copy each quote exactly as the line has it."
    }

    static func memoryTask(question: String, mention: String?, recall: Recall) -> String {
        """
        <earlier_conversations>
        \(recall.prompt)
        </earlier_conversations>\(otherLanguages(recall))

        \(mention.map { """
        In the conversation going on now, someone just referred to an earlier one:
        <just_said>
        \($0)
        </just_said>
        What they mean, in a colleague's words: "\(question)"

        Find the moment they mean and remind them what was said there. found is true only when these lines are clearly what they mean: nobody asked, so a wrong guess is worse than nothing.
        """ } ?? "Question: \"\(question)\"")
        """
    }

    static let memorySchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["found", "moments", "headline", "detail"],
        "properties": [
            "found": ["type": "boolean"],
            "moments": [
                "type": "array",
                "items": [
                    "type": "object",
                    "additionalProperties": false,
                    "required": ["ref", "quote"],
                    "properties": ["ref": ["type": "string"], "quote": ["type": "string"]] as [String: Any],
                ] as [String: Any],
            ] as [String: Any],
            "headline": ["type": "string"],
            "detail": ["type": "string"],
        ] as [String: Any],
    ]

    /// Added to a question asked during a session, when earlier ones bear on it.
    static func earlierForQuestion(_ recall: Recall) -> String {
        """
        These are passages from earlier conversations of the same people. They were not said in the discussion above. Each line starts with its id, such as B14.
        <earlier_conversations>
        \(recall.prompt)
        </earlier_conversations>\(otherLanguages(recall))

        When the question is about what was said then, answer from these lines, without web_search:
        \(memoryRules)
        - sources: for each line the answer rests on (1 to 3), url is the line's id and title is words copied exactly from that line, 4 to 25 of them. Then confidence "high" and verdict "n/a". The rules about web_search results don't apply to these.
        - When they don't answer it, say plainly that it didn't come up, with no sources and confidence "medium".\(recall.unread.map { " Also say: \"\($0)\"" } ?? "")
        """
    }

    /// Added to the check on new lines when the session is in a project that has earlier ones.
    static let triageEarlier = """

earlier: separately from the check, did someone in the new lines refer to something from an earlier conversation, not this one ("last time we talked about…", "as Ana said in episode 3", "we went over this a few weeks ago")? Then say what they mean, as one short question that can be looked up in notes of those conversations: "What did Ana say about rent caps in episode 3?". Otherwise "". It has to be a particular thing somebody said or that was settled then: a greeting, today's episode number, "finally we get to this", or that there was an earlier conversation at all is nothing to look up. A question put to Theseus doesn't count: it is answered separately. Something said earlier in this same discussion doesn't count either, and neither does a book, a show or a talk elsewhere. It can be filled in when check is false.
"""
}
