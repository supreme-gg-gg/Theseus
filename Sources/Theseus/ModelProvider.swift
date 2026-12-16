import Foundation

/// Which LLM service does the research and the argument map.
/// Both providers sit behind `ResearchModel`, so the engine never talks to one directly.
enum Provider: String, Codable, CaseIterable, Identifiable {
    case gemini, claude
    var id: String { rawValue }
    var title: String { self == .gemini ? "Gemini" : "Claude" }
    var defaultModel: String { self == .gemini ? GeminiClient.defaultModel : ClaudeClient.defaultModel }

    /// Wording that differs between providers inside the prompts.
    var searchToolName: String { self == .gemini ? "Google Search" : "web_search" }
    var finishInstruction: String {
        self == .gemini
            ? "Always finish by replying with the JSON object {\"cards\": [...]} and nothing else."
            : "Always finish by calling the show_cards tool exactly once."
    }
    var deliverInstruction: String {
        self == .gemini ? "Reply with the cards JSON" : "Call show_cards"
    }
}

enum Effort: String { case low, medium, high }

struct LLMError: LocalizedError {
    enum Kind { case noCredentials, auth, rateLimit, refusal, network, api, format }
    var kind: Kind
    var message: String
    var errorDescription: String? { message }
}

/// The transcript plus the task, split so a provider can cache the stable older part.
struct PromptInput {
    var intro: String         // e.g. "Full transcript of the discussion so far:"
    var stableLines: String   // older lines; changes only every 40 lines ("" if none)
    var recentLines: String   // the rest
    var task: String          // per-call instructions, after the transcript
}

struct ResearchResult: Sendable {
    var cardsJSON: Data?                 // {"cards": [...]}; nil if the model showed nothing
    var searchedURLs: [String: String]   // normalized url -> title, from real searches this turn
    var usage: Usage
}

protocol ResearchModel: Sendable {
    var provider: Provider { get }
    var model: String { get }
    /// Search the web and return research cards.
    func research(system: String, input: PromptInput, maxSearches: Int, effort: Effort) async throws -> ResearchResult
    /// Return JSON that follows `schema` (used for the argument map).
    func structured(system: String, input: PromptInput, schema: [String: Any], effort: Effort) async throws -> (Data, Usage)
}

/// Engine settings. The app reads them from UserDefaults each call; the CLI passes fixed ones.
struct EngineConfig {
    var provider: Provider
    var model: String
    var proactiveCardLifetime: Double = 90

    static func fromDefaults() -> EngineConfig {
        let d = UserDefaults.standard
        let provider = Provider(rawValue: d.string(forKey: "provider") ?? "") ?? .claude
        let model = d.string(forKey: "model.\(provider.rawValue)") ?? ""
        let lifetime = d.double(forKey: "proactiveCardLifetime")
        return EngineConfig(provider: provider, model: model.isEmpty ? provider.defaultModel : model,
                            proactiveCardLifetime: lifetime > 0 ? lifetime : 90)
    }

    func makeModel() -> any ResearchModel {
        switch provider {
        case .gemini: return GeminiClient(model: model)
        case .claude: return ClaudeClient(model: model)
        }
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

    static func sleep(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }
}

/// API keys: Settings (Keychain) first, then the environment. The CLI also loads a .env file into the environment.
enum APIKeys {
    static func gemini() -> String? {
        if let k = Keychain.loadKey(account: Keychain.geminiAccount), !k.isEmpty { return k }
        let env = ProcessInfo.processInfo.environment
        for name in ["GEMINI_API_KEY", "GOOGLE_API_KEY"] {
            if let k = env[name], !k.isEmpty { return k }
        }
        return nil
    }

    static func describeGemini() -> String {
        if let k = Keychain.loadKey(account: Keychain.geminiAccount), !k.isEmpty { return "API key from Settings" }
        let env = ProcessInfo.processInfo.environment
        if env["GEMINI_API_KEY"]?.isEmpty == false { return "GEMINI_API_KEY" }
        if env["GOOGLE_API_KEY"]?.isEmpty == false { return "GOOGLE_API_KEY" }
        return "none"
    }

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
