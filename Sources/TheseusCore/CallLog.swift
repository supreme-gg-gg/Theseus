import Foundation

/// One model call, as one line of `calls.jsonl` in the session folder: what it was for, what it cost and what came of it.
/// The names are OpenTelemetry's for generative AI (github.com/open-telemetry/semantic-conventions-genai), so a trace
/// exporter could send them as they are. The `theseus.` ones are ours. No transcript text, no key.
struct CallRecord: Codable, Sendable {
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

extension CallRecord {
    /// Reads a line back, for a run that is carried on (`theseus import`).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        self.init(step: try c.decode(String.self, forKey: .step), line: try c.decode(Int.self, forKey: .line),
                  startedAt: try c.decode(Date.self, forKey: .startedAt), requestModel: try c.decode(String.self, forKey: .requestModel))
        seconds = try c.decode(Double.self, forKey: .seconds)
        responseModel = try c.decodeIfPresent(String.self, forKey: .responseModel)
        usage.cacheRead = try c.decode(Int.self, forKey: .cacheRead)
        usage.cacheWrite = try c.decode(Int.self, forKey: .cacheWrite)
        usage.input = try c.decode(Int.self, forKey: .input) - usage.cacheRead - usage.cacheWrite
        usage.output = try c.decode(Int.self, forKey: .output)
        usage.searches = try c.decode(Int.self, forKey: .searches)
        usage.cost = try c.decode(Double.self, forKey: .cost)
        outcome = try c.decode(String.self, forKey: .outcome)
        dropped = try c.decodeIfPresent([String].self, forKey: .dropped) ?? []
        errorType = try c.decodeIfPresent(String.self, forKey: .errorType)
        errorMessage = try c.decodeIfPresent(String.self, forKey: .errorMessage)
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
