import Foundation

/// Engine settings. Two models: a strong one for research cards (accuracy matters: no wrong cards)
/// and a cheap, fast one for the argument map (it runs every ~25 s, so cost and latency matter most).
/// The app reads them from UserDefaults each call; the CLI passes fixed ones.
struct EngineConfig {
    static let defaultResearchModel = "claude-opus-5-5"
    static let defaultMapModel = "claude-haiku-5-5"
    /// Unprompted cards in the short-chat profile. The Opus vs Sonnet test (Dec 17, 4 clips) chose Opus:
    /// Sonnet made half as many cards and one of its 13 was wrong; Opus had none wrong in 25.
    static let defaultShortChatCardModel = "claude-opus-5-5"

    var researchModel: String = EngineConfig.defaultResearchModel
    var mapModel: String = EngineConfig.defaultMapModel
    /// Model for unprompted cards; nil uses researchModel (asked questions always use researchModel).
    var cardModel: String? = nil
    var proactiveCardLifetime: Double = 180
    var profile: EngineProfile = .platformDefault
    /// Reasoning notes (Settings, or `replay --reasoning off`). Only on Eager, and they come from the map step, so no map, no notes.
    var reasoningNotes = true
    /// The cheap model searches for an unprompted card and the card model writes it from what was found, searching
    /// again only when that falls short. Off: the card model searches. Asked questions always search on the
    /// research model. `defaults write` key "cards.cheapSearch", or `replay --card-search cheap|card`.
    /// Off: on one 54-minute talk it cost about $1.75 an hour against $1.97 (leaving out two runaway Opus replies),
    /// and 4 of its 37 cards over two runs were wrong, against 1 of 19. Passages lost who said something or in which year, and
    /// a weak source's "highest in the world" was taken as fact. A prompt fix for the first didn't hold.
    static let defaultCheapSearch = false
    var cheapSearch = EngineConfig.defaultCheapSearch

    /// The live map step in two calls: a quick one for where the talk is, and one that reads what was said on the topic
    /// since its last read to say what was argued. nil: as the profile has it (`EngineProfile.twoCallMap`).
    /// `defaults write` key "map.split", or `replay --map-step one|two`.
    var splitMap: Bool? = nil
    var twoCallMap: Bool { splitMap ?? profile.twoCallMap }

    static func fromDefaults() -> EngineConfig {
        let d = UserDefaults.standard
        let research = d.string(forKey: "model.research") ?? ""
        let map = d.string(forKey: "model.map") ?? ""
        let card = d.string(forKey: "model.card") ?? ""
        let lifetime = d.double(forKey: "proactiveCardLifetime")
        let profile = EngineProfile.platformDefault
        return EngineConfig(researchModel: research.isEmpty ? defaultResearchModel : research,
                            mapModel: map.isEmpty ? defaultMapModel : map,
                            cardModel: card.isEmpty ? profile.defaultCardModel : card,
                            proactiveCardLifetime: lifetime > 0 ? lifetime : 180,
                            profile: profile,
                            reasoningNotes: d.object(forKey: "reasoningNotes") as? Bool ?? true,
                            cheapSearch: d.object(forKey: "cards.cheapSearch") as? Bool ?? defaultCheapSearch,
                            splitMap: d.object(forKey: "map.split") as? Bool)
    }

    func research() -> ClaudeClient { ClaudeClient(model: researchModel) }
    func cards() -> ClaudeClient { ClaudeClient(model: cardModel ?? researchModel) }
    func map() -> ClaudeClient { ClaudeClient(model: mapModel) }
}

/// How the engine paces itself. `.mac` is tuned for long recorded sessions;
/// `.shortChat` for ~20-minute chats on the phone: quicker map steps, fewer and cheaper
/// searches, no periodic regrouping. Past `longChatAfter` a short chat falls back to the Mac's
/// merger and global-pass cadence so the topic list stays tidy.
struct EngineProfile: Sendable, Equatable {
    var name: String
    /// Live map step: at most this often, once this many new words arrived.
    var mapMinInterval: TimeInterval
    var mapMinNewWords: Int
    /// The live map step in two calls (see `EngineConfig.splitMap`). On for long sessions: on the Shapiro debate it
    /// covered as much of the reference as the one call or more, with a third fewer points added and half as many folded
    /// away again, and topics and the "now" marker move twice as often. Off on the phone, where the one call already
    /// runs every 20 s: there the two calls made a thinner map, no sooner.
    var twoCallMap: Bool
    /// In two calls: the quick call that says where the talk is runs at most this often.
    var whereInterval: TimeInterval
    /// What was argued is added to the map once the first words not read yet are this old (half that on a topic with
    /// no points yet), at most this many points at a time.
    var pointsInterval: TimeInterval
    var maxNewPoints: Int
    var proactiveSearches: Int
    var askSearches: Int
    /// Merge the active topic every ~10 minutes / once it is crowded (always merged on leaving it).
    var periodicMerge: Bool
    /// First global pass when the central question is still unset, in seconds (nil: wait for the usual cadence).
    var firstQuestionAfter: TimeInterval?
    /// Run a final global pass when the session ends.
    var tidyAtEnd: Bool
    var gapsPerTopic: Int
    /// Unprompted cards never fade (the phone keeps them in a scrolling stack).
    var cardsStay: Bool
    /// Unprompted cards stop once the session's estimated cost reaches this many dollars. Asking still works.
    /// Phone: $2.50, about an hour at the measured top rate (Dec 18: $0.40–0.77 per 20-minute chat on Opus).
    var costCeiling: Double?
    /// After this long, use the Mac's merger and global-pass cadence.
    var longChatAfter: TimeInterval?
    var defaultCardModel: String?

    static let mac = EngineProfile(name: "mac", mapMinInterval: 40, mapMinNewWords: 15, twoCallMap: true, whereInterval: 20, pointsInterval: 15, maxNewPoints: 3,
                                   proactiveSearches: 2, askSearches: 3, periodicMerge: true, firstQuestionAfter: nil,
                                   tidyAtEnd: true, gapsPerTopic: 2, cardsStay: false, costCeiling: nil,
                                   longChatAfter: nil, defaultCardModel: nil)

    static let shortChat = EngineProfile(name: "short", mapMinInterval: 20, mapMinNewWords: 15, twoCallMap: false, whereInterval: 20, pointsInterval: 20, maxNewPoints: 2,
                                         proactiveSearches: 1, askSearches: 2, periodicMerge: false, firstQuestionAfter: 180,
                                         tidyAtEnd: true, gapsPerTopic: 1, cardsStay: true, costCeiling: 2.5,
                                         longChatAfter: 1200, defaultCardModel: EngineConfig.defaultShortChatCardModel)

    /// Set by the Mac app's `--profile` flag (tests run the phone's settings on the Mac's audio path).
    nonisolated(unsafe) static var override: EngineProfile?

    static var platformDefault: EngineProfile {
        if let o = override { return o }
        #if os(iOS)
        return .shortChat
        #else
        return .mac
        #endif
    }

    static func named(_ name: String) -> EngineProfile? {
        switch name { case "mac": return .mac; case "short", "shortChat", "phone": return .shortChat; default: return nil }
    }
}

enum Effort: String { case low, medium, high }

struct LLMError: LocalizedError {
    enum Kind: String { case noCredentials, auth, rateLimit, refusal, network, api, format, cutOff }
    var kind: Kind
    var message: String
    /// What a call that did answer (refused or cut off) still cost, so it can be counted.
    var usage: Usage? = nil
    var model: String? = nil
    /// The HTTP status and the API's own code for the error, when it answered with one.
    var status: Int? = nil
    var code: String? = nil
    var errorDescription: String? { message }
}

/// The transcript plus the task, split so the older part can be cached.
struct PromptInput {
    var intro: String               // e.g. "Full transcript of the discussion so far:"
    /// Older lines in full blocks of `Session.stableBlockLines`; a block never changes once full.
    var stableBlocks: [String] = []
    var recentLines: String         // the rest
    var task: String                // per-call instructions, after the transcript
    var cache = true                // false for short windows that change every call: caching would only add write cost

    /// A task with no transcript.
    static func task(_ text: String) -> PromptInput { PromptInput(intro: "", recentLines: "", task: text, cache: false) }
}

struct ResearchResult: Sendable {
    var cardsJSON: Data?                 // {"cards": [...]}, the show_cards input; nil if it was never called
    var searchedURLs: [String: String]   // normalized url -> title, from real searches this turn
    var usage: Usage
    /// The model called show_cards. False when the turn ended without it (max_tokens, the pause limit, plain text).
    var finished: Bool
    /// The model that actually answered: a server-side fallback can differ from the one requested.
    var model: String
}

/// What the cheap model found on the web for a claim (`ClaudeClient.gatherEvidence`).
struct Evidence: Sendable {
    struct Passage: Decodable, Sendable, Equatable { var url, title, date, passage: String }
    var passages: [Passage] = []
    var searchedURLs: [String: String] = [:]   // normalized url -> title
    var usage = Usage()
    var model = ""
}

struct EvidenceDTO: Decodable { var passages: [Evidence.Passage] }

/// When to refresh the card model's cached transcript. The cache lives 5 minutes from its last use, and
/// loading it again costs about 25 times what a refresh does, so a quiet stretch is bridged with refreshes.
struct CacheKeepAlive {
    /// Refresh this long after the last use, but not once the cache may be gone (that would pay for a reload).
    static let after: TimeInterval = 270, gone: TimeInterval = 295
    /// About half an hour of refreshes; if no card was checked by then, let it lapse.
    static let maxInARow = 7

    private(set) var lastUse: Date?
    private(set) var inARow = 0

    mutating func used(at now: Date) { lastUse = now; inARow = 0 }
    mutating func refreshed(at now: Date) { lastUse = now; inARow += 1 }
    mutating func lost() { lastUse = nil }

    func isDue(at now: Date) -> Bool {
        guard let lastUse, inARow < Self.maxInARow else { return false }
        let idle = now.timeIntervalSince(lastUse)
        return idle >= Self.after && idle < Self.gone
    }
}

// MARK: - Prices (US$ per million tokens, Anthropic list prices, Nov 2026)

enum Pricing {
    struct Rate { var input, output, cacheRead, cacheWrite: Double }

    /// Web search is billed per search on top of tokens ($10 per 1,000 searches).
    static let perSearch = 0.01

    static func rate(_ model: String) -> Rate {
        if model.contains("haiku-5-5") { return Rate(input: 0.10, output: 0.50, cacheRead: 0.01, cacheWrite: 0.125) }
        if model.contains("sonnet-5-5") { return Rate(input: 2, output: 10, cacheRead: 0.10, cacheWrite: 2.5) }
        if model.contains("sonnet") { return Rate(input: 2, output: 10, cacheRead: 0.20, cacheWrite: 2.5) }
        if model.contains("opus-5-5") { return Rate(input: 4, output: 20, cacheRead: 0.20, cacheWrite: 5) }
        if model.contains("opus") { return Rate(input: 5, output: 25, cacheRead: 0.50, cacheWrite: 6.25) }
        return Rate(input: 4, output: 20, cacheRead: 0.20, cacheWrite: 5)
    }

    /// Haiku 5.5 prompts over 100K tokens are billed at $0.50 / $2.50 per million (input / output);
    /// the cache rates scale with input.
    static let longPromptTokens = 100_000

    /// The price of one API response (the long-prompt rate depends on that response's prompt size).
    static func dollars(_ u: Usage, model: String) -> Double {
        var r = rate(model)
        if model.contains("haiku-5-5"), u.input + u.cacheRead + u.cacheWrite > longPromptTokens {
            r = Rate(input: 0.50, output: 2.50, cacheRead: 0.05, cacheWrite: 0.625)
        }
        let tokens = Double(u.input) * r.input + Double(u.output) * r.output
            + Double(u.cacheRead) * r.cacheRead + Double(u.cacheWrite) * r.cacheWrite
        return tokens / 1_000_000 + Double(u.searches) * perSearch
    }
}

// MARK: - Shared HTTP helpers

enum HTTP {
    static func normalizeURL(_ s: String) -> String {
        guard var c = URLComponents(string: s.trimmingCharacters(in: .whitespaces)) else { return s }
        c.fragment = nil
        var out = c.string ?? s
        if out.hasSuffix("/") { out.removeLast() }
        return out
    }
}

enum APIKeys {
    /// Reads KEY=VALUE lines into the process environment, without overriding what is already set.
    static func loadDotEnv(_ url: URL) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        for raw in text.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") || !line.contains("=") { continue }
            if line.hasPrefix("export ") { line.removeFirst(7) }
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            var value = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            if value.count >= 2, let f = value.first, f == "\"" || f == "'", value.last == f {
                value = String(value.dropFirst().dropLast())
            }
            if getenv(key) == nil { setenv(key, value, 0) }
        }
    }
}
