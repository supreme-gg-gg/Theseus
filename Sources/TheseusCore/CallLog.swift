import Foundation

/// One model call, as one line of `calls.jsonl` in the session folder: what it was for, what it cost and what came of it.
/// The names are OpenTelemetry's for generative AI (github.com/open-telemetry/semantic-conventions-genai), so a trace
/// exporter could send them as they are. The `theseus.` ones are ours. No transcript text, no key.
struct CallRecord: Encodable, Sendable {
    /// What the call was for: triage, search, proactive, refresh, ask, map, merge, tidy, reasoning.
    var step: String
    /// The newest transcript line when it began.
    var line: Int
    /// In the session's time; `seconds` is real time.
    var startedAt: Date
    var seconds = 0.0
    var requestModel: String
    var responseModel: String?
    var usage = Usage()
    /// In a word or two, so that calls can be counted by it.
    var outcome = ""
    /// Why the rules in code dropped something from the reply, once for each thing.
    var dropped: [String] = []
    var errorType: String?
    var errorMessage: String?

    private enum Key: String, CodingKey {
        case startedAt = "timestamp", step = "theseus.step", line = "theseus.line", outcome = "theseus.outcome", dropped = "theseus.dropped"
        case searches = "theseus.searches", cost = "theseus.cost_usd"
        case operation = "gen_ai.operation.name", provider = "gen_ai.provider.name"
        case requestModel = "gen_ai.request.model", responseModel = "gen_ai.response.model"
        case seconds = "gen_ai.client.inference.duration"
        case input = "gen_ai.usage.input_tokens", cacheRead = "gen_ai.usage.cache_read.input_tokens"
        case cacheWrite = "gen_ai.usage.cache_write.input_tokens", output = "gen_ai.usage.output_tokens"
        case errorType = "error.type", errorMessage = "error.message"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(startedAt, forKey: .startedAt)
        try c.encode(step, forKey: .step)
        try c.encode(line, forKey: .line)
        try c.encode(outcome, forKey: .outcome)
        if !dropped.isEmpty { try c.encode(dropped, forKey: .dropped) }
        try c.encode("chat", forKey: .operation)
        try c.encode("anthropic", forKey: .provider)
        try c.encode(requestModel, forKey: .requestModel)
        try c.encodeIfPresent(responseModel, forKey: .responseModel)
        try c.encode((seconds * 1000).rounded() / 1000, forKey: .seconds)
        // The convention counts cached tokens as input too. `Usage.input` is only the uncached ones.
        try c.encode(usage.input + usage.cacheRead + usage.cacheWrite, forKey: .input)
        try c.encode(usage.cacheRead, forKey: .cacheRead)
        try c.encode(usage.cacheWrite, forKey: .cacheWrite)
        try c.encode(usage.output, forKey: .output)
        try c.encode(usage.searches, forKey: .searches)
        try c.encode((usage.cost * 1_000_000).rounded() / 1_000_000, forKey: .cost)
        try c.encodeIfPresent(errorType, forKey: .errorType)
        try c.encodeIfPresent(errorMessage, forKey: .errorMessage)
    }
}

/// Why the accuracy rules dropped an unprompted card (`Session.cards(from:…)`).
enum CardDrop: String {
    case noSource = "no source from this search", lowConfidence = "low confidence", noDetail = "no detail"
    case weakDispute = "disputed without high confidence"
}

/// Why the map's rules dropped an edit (`ArgumentMap.applying`).
enum MapDrop: String {
    case overLimit = "over the limit of new points", outsideTopic = "outside the topic", noLabel = "no usable label"
}

extension CallRecord {
    /// Lines that never got onto a session's map, worked out from its call log: what Claude declined, and what was said
    /// after the last step that worked. For a session that wasn't ended, or was saved before the map kept them.
    static func unmappedLines(in dir: URL, count: Int) -> [Int] {
        struct Call: Decodable {
            var step: String, line: Int, outcome: String, error: String?
            enum CodingKeys: String, CodingKey { case step = "theseus.step", line = "theseus.line", outcome = "theseus.outcome", error = "error.type" }
        }
        let text = (try? String(contentsOf: dir.appendingPathComponent("calls.jsonl"), encoding: .utf8)) ?? ""
        let calls = text.split(separator: "\n").compactMap { try? JSONDecoder().decode(Call.self, from: Data($0.utf8)) }
        var out: [Int] = [], routed: Int?, read = 0
        for c in calls {
            switch (c.step, c.error) {
            case ("where", nil), ("map", nil): routed = c.line
            case ("where", _), ("map", _): routed = routed ?? 0
            case ("points", "refusal"):   // anything else that fails is read again later
                if c.line > read { out += (read + 1)...c.line }
                read = max(read, c.line)
            case ("points", nil): read = max(read, c.line)
            default: break
            }
        }
        if let routed, routed < count { out += (routed + 1)...count }
        return out.filter { $0 <= count }
    }
}
