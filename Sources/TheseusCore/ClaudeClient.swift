import Foundation

/// How long Haiku's replies may get, thinking included. Now and then one runs away until it hits its limit: on Dec 22 two
/// map steps wrote 16,000 tokens, over 40 s each, for nothing. The longest normal ones in five 54-minute runs were 810
/// tokens (triage), 1,820 (map step), 7,700 (merge) and 1,400 (tidy).
enum ReplyLimit {
    static let triage = 2000, mapStep = 3000, points = 5000, merge = 16_000, tidy = 3000
    /// Looking up earlier sessions of a project: which topics to open, and the answer from them.
    static let recall = 2000, memory = 2000
    /// Connecting a session to earlier ones, thinking included.
    static let filing = 10_000
}

/// Minimal Claude Messages API client over URLSession (there is no official Swift SDK).
/// Three call shapes, and one that only keeps the prompt cache warm (`refreshCache`):
///  - research(): web search (server-side) + the `show_cards` client tool
///  - gatherEvidence(): web search that returns passages for research() to judge
///  - structured(): JSON constrained by a schema (structured outputs), used for the argument map
struct ClaudeClient: Sendable {
    typealias ClaudeError = LLMError

    var model: String

    /// The input as content blocks. With caching, each full block of older lines is its own text block, so it
    /// stays byte-identical from call to call. The cache breakpoint goes on the last of them (the system
    /// prompt has the other), so a call reads the older transcript from the cache and pays full price only for
    /// the newest lines and the task, which change every call and get no breakpoint. A breakpoint finds an
    /// earlier cache entry at most 20 blocks back; past 18 blocks a second breakpoint, on a block that was
    /// once the last one, keeps such an entry in reach. At most 3 breakpoints in all (the API allows 4).
    static func blocks(_ input: PromptInput) -> [[String: Any]] {
        if input.intro.isEmpty && input.stableBlocks.isEmpty && input.recentLines.isEmpty {
            return [["type": "text", "text": input.task]]
        }
        let header = "\(input.intro)\n<transcript>\n"
        let footer = "</transcript>"
        let recent = input.recentLines.isEmpty ? footer : input.recentLines + "\n" + footer
        guard input.cache, !input.stableBlocks.isEmpty else {
            let stable = input.stableBlocks.map { $0 + "\n" }.joined()
            return [["type": "text", "text": header + stable + recent], ["type": "text", "text": input.task]]
        }
        let cache: [String: Any] = ["type": "ephemeral"]
        let n = input.stableBlocks.count
        var marked: Set<Int> = [n - 1]
        if n > 18 { marked.insert((n - 1) / 16 * 16 - 1) }
        var out: [[String: Any]] = input.stableBlocks.enumerated().map { i, text in
            var block: [String: Any] = ["type": "text", "text": (i == 0 ? header : "") + text + "\n"]
            if marked.contains(i) { block["cache_control"] = cache }
            return block
        }
        out.append(["type": "text", "text": recent])
        out.append(["type": "text", "text": input.task])
        return out
    }

    /// Server-side refusal fallback exists for Opus and Sonnet, not Haiku, and not on accounts that rejected it.
    private var supportsFallbacks: Bool { !model.contains("haiku") && !Self.fallbacksRejected.isSet }
    /// Set once the account rejects the refusal-fallback beta, so later calls don't fail and retry first.
    private static let fallbacksRejected = Flag()

    // MARK: Research (web search + show_cards)

    /// A normal check writes at most about 800 tokens. Now and then a reply runs away and fills whatever limit it is
    /// given: two of 24 checks did on Dec 22, at about 37 cents and 108 s each, for no card.
    static let checkMaxTokens = 3000

    /// `maxTokens`: a reply cut off there counts as unfinished.
    /// `fallback`: let another model answer when this one declines. Off where that answer wouldn't be used.
    func research(system: String, input: PromptInput, maxSearches: Int, effort: Effort, maxTokens: Int = 16000,
                  fallback: Bool) async throws -> ResearchResult {
        var request = researchBody(system: system, input: input, maxSearches: maxSearches, effort: effort, fallback: fallback)
        request["max_tokens"] = maxTokens
        var messages = request["messages"] as? [[String: Any]] ?? []
        var searched: [String: String] = [:]
        var usage = Usage()
        var container: String?
        var served = model

        // Resume `pause_turn` (the server-side tool loop hit its limit) a few times at most.
        for _ in 0..<4 {
            var body = request
            body["messages"] = messages
            if let container { body["container"] = container }

            // No retry after a timeout: a research call that ran 5 minutes would only run again.
            let response = try await send(body, retryTimeouts: false)
            served = answeringModel(response)
            usage = usage + self.usage(of: response)
            if let c = response["container"] as? [String: Any], let id = c["id"] as? String { container = id }

            let content = response["content"] as? [[String: Any]] ?? []
            Self.collectSearchResults(content, into: &searched)

            let stop = response["stop_reason"] as? String
            if stop == "refusal" { throw ClaudeError(kind: .refusal, message: "Claude declined this request.", usage: usage, model: served) }

            if stop == "max_tokens" { break }   // a show_cards call in it is only half there

            if let call = content.first(where: { ($0["type"] as? String) == "tool_use" && ($0["name"] as? String) == "show_cards" }),
               let input = call["input"] {
                let data = try? JSONSerialization.data(withJSONObject: input)
                return ResearchResult(cardsJSON: data, searchedURLs: searched, usage: usage, finished: true, model: served)
            }
            if stop == "pause_turn" {
                messages.append(["role": "assistant", "content": content])
                continue
            }
            break   // the turn ended without calling show_cards
        }
        return ResearchResult(cardsJSON: nil, searchedURLs: searched, usage: usage, finished: false, model: served)
    }

    private func researchBody(system: String, input: PromptInput, maxSearches: Int, effort: Effort, fallback: Bool) -> [String: Any] {
        var body = baseBody(system: system, effort: effort, fallback: fallback)
        body["tools"] = [Prompts.webSearchTool(maxUses: maxSearches), Prompts.showCardsTool]
        body["tool_choice"] = ["type": "auto"]
        body["messages"] = [["role": "user", "content": Self.blocks(input)]]
        return body
    }

    /// Reads the cached part of an unprompted card's research() call again without generating anything, which
    /// restarts its 5-minute lifetime. Everything but the task has to match the research call, or it hits another cache entry.
    func refreshCache(system: String, input: PromptInput, maxSearches: Int, effort: Effort) async throws -> (Usage, String) {
        var body = researchBody(system: system, input: input, maxSearches: maxSearches, effort: effort, fallback: false)
        body["max_tokens"] = 0
        let response = try await send(body)
        return (usage(of: response), answeringModel(response))
    }

    // MARK: Evidence (web search on the cheap model)

    /// Searches the web for a claim and returns the passages that bear on it, for research() to judge.
    /// Passages from a page the search didn't return are dropped.
    func gatherEvidence(claim: String, maxSearches: Int) async throws -> Evidence {
        var tool = Prompts.webSearchTool(maxUses: maxSearches)
        tool["allowed_callers"] = ["direct"]   // the default filters results in code first: slower, and dearer than this model reading them
        var messages: [[String: Any]] = [["role": "user", "content": Prompts.evidenceTask(claim: claim)]]
        var out = Evidence()
        for _ in 0..<3 {
            var body = baseBody(system: Prompts.evidenceSystem, effort: .low)
            body["output_config"] = ["effort": Effort.low.rawValue,
                                     "format": ["type": "json_schema", "schema": Prompts.evidenceSchema] as [String: Any]] as [String: Any]
            body["tools"] = [tool]
            body["messages"] = messages
            let response = try await send(body, retryTimeouts: false)
            out.usage = out.usage + usage(of: response)
            out.model = answeringModel(response)
            let content = response["content"] as? [[String: Any]] ?? []
            Self.collectSearchResults(content, into: &out.searchedURLs)
            let stop = response["stop_reason"] as? String
            if stop == "pause_turn" {
                messages.append(["role": "assistant", "content": content])
                continue
            }
            guard stop == "end_turn" else { break }   // refused or cut off: no passages, so the card model searches
            let text = content.filter { ($0["type"] as? String) == "text" }.compactMap { $0["text"] as? String }.joined()
            out.passages = Self.passages(Data(text.utf8), searched: out.searchedURLs)
            break
        }
        return out
    }

    /// The evidence reply's passages, keeping only those from pages the search returned.
    static func passages(_ json: Data, searched: [String: String]) -> [Evidence.Passage] {
        let dto = try? JSONDecoder().decode(EvidenceDTO.self, from: json)
        return (dto?.passages ?? []).filter {
            !$0.passage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && searched[HTTP.normalizeURL($0.url)] != nil
        }
    }

    /// The model named in a response, as the requested id when it is the same model (the API may add a date).
    private func answeringModel(_ response: [String: Any]) -> String {
        guard let m = response["model"] as? String, !m.isEmpty else { return model }
        return m.hasPrefix(model) ? model : m
    }

    // MARK: Structured JSON output

    /// Returns the JSON text, the usage and the model that answered.
    func structured(system: String, input: PromptInput, schema: [String: Any], effort: Effort,
                    maxTokens: Int = 16000, fallback: Bool = true) async throws -> (Data, Usage, String) {
        let userBlocks = Self.blocks(input)
        var body = baseBody(system: system, effort: effort, fallback: fallback)
        body["max_tokens"] = maxTokens
        body["output_config"] = ["effort": effort.rawValue, "format": ["type": "json_schema", "schema": schema] as [String: Any]] as [String: Any]
        body["messages"] = [["role": "user", "content": userBlocks]]

        let response = try await send(body)
        let stop = response["stop_reason"] as? String
        if stop == "refusal" || stop == "max_tokens" {
            let u = usage(of: response)
            if stop == "max_tokens" {
                NSLog("[Theseus] structured reply cut off after %d output tokens", u.output)
            }
            throw ClaudeError(kind: stop == "refusal" ? .refusal : .cutOff,
                              message: stop == "refusal" ? "Claude declined this request." : "The reply was cut off (max_tokens).",
                              usage: u, model: answeringModel(response))
        }
        let text = (response["content"] as? [[String: Any]] ?? [])
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        return (Data(text.utf8), usage(of: response), answeringModel(response))
    }

    /// Settings' Test key on both apps: one tiny call on the cheap model. nil when the key works, else the error.
    static func testKey() async -> String? {
        let schema: [String: Any] = ["type": "object", "properties": ["ok": ["type": "boolean"]],
                                     "required": ["ok"], "additionalProperties": false]
        do {
            _ = try await ClaudeClient(model: EngineConfig.defaultMapModel).structured(
                system: "Reply with {\"ok\": true}.", input: .task("Is this working?"), schema: schema, effort: .low)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: Plumbing

    private func baseBody(system: String, effort: Effort, fallback: Bool = true) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            // Thinking is always on for Opus 5.5 (adaptive); effort controls depth and latency.
            "output_config": ["effort": effort.rawValue],
            "system": [["type": "text", "text": system, "cache_control": ["type": "ephemeral"]] as [String: Any]],
        ]
        // Server-side refusal fallback (beta): if a safety classifier declines,
        // the API retries on a fallback model inside the same call.
        if fallback && supportsFallbacks { body["fallbacks"] = "default" }
        return body
    }

    /// Tests: answers each request instead of the API (a canned reply, or an error it throws).
    nonisolated(unsafe) static var standIn: (([String: Any]) async throws -> [String: Any])?

    private func send(_ body: [String: Any], retryTimeouts: Bool = true) async throws -> [String: Any] {
        if let standIn = Self.standIn { return try await standIn(body) }
        guard let cred = await Credentials.shared.current() else {
            throw ClaudeError(kind: .noCredentials, message: "No Claude API key. Add one in Settings (⌘,) or set ANTHROPIC_API_KEY.")
        }
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 300   // research with several searches can take minutes
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if body["fallbacks"] != nil {
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        switch cred {
        case .apiKey(let k): request.setValue(k, forHTTPHeaderField: "x-api-key")
        case .bearer(let t): request.setValue("Bearer \(t)", forHTTPHeaderField: "authorization")
        }
        request.httpBody = try RequestJSON.data(body)

        var attempt = 0
        while true {
            attempt += 1
            let data: Data
            let http: HTTPURLResponse
            do {
                let (d, r) = try await URLSession.shared.data(for: request)
                data = d
                http = r as! HTTPURLResponse
            } catch {
                let timedOut = (error as? URLError)?.code == .timedOut
                if attempt < 3 && (retryTimeouts || !timedOut) { try await Task.sleep(nanoseconds: 2_000_000_000); continue }
                throw ClaudeError(kind: .network, message: timedOut ? "The Claude API didn't answer in time."
                                                                    : "Can't reach the Claude API: \(error.localizedDescription)")
            }
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if (200..<300).contains(http.statusCode) { return json }

            let message = ((json["error"] as? [String: Any])?["message"] as? String) ?? "HTTP \(http.statusCode)"
            // If this account or model doesn't accept the refusal-fallback beta, drop it for good and retry.
            if http.statusCode == 400, message.lowercased().contains("fallback"), body["fallbacks"] != nil {
                Self.fallbacksRejected.set()
                var stripped = body
                stripped.removeValue(forKey: "fallbacks")
                NSLog("[Theseus] Retrying without server-side fallbacks: %@", message)
                return try await send(stripped, retryTimeouts: retryTimeouts)
            }
            let retryable = [408, 429, 500, 502, 503, 504, 529].contains(http.statusCode)
            if retryable && attempt < 3 {
                let retryAfter = Double(http.value(forHTTPHeaderField: "retry-after") ?? "") ?? Double(attempt * 3)
                try await Task.sleep(nanoseconds: UInt64(min(retryAfter, 20) * 1_000_000_000))
                continue
            }
            let status = http.statusCode
            let code = ((json["error"] as? [String: Any])?["details"] as? [String: Any])?["error_code"] as? String
            switch status {
            case 401, 403: throw ClaudeError(kind: .auth, message: "Claude rejected the credentials: \(message)", status: status, code: code)
            case 429: throw ClaudeError(kind: .rateLimit, message: "Rate limited: \(message)", status: status, code: code)
            default: throw ClaudeError(kind: .api, message: "Claude API error \(status): \(message)", status: status, code: code)
            }
        }
    }

    /// One response's tokens, searches and price (priced per response: long prompts cost more on some models).
    /// When a model declined and another answered, the declined attempt is only in `iterations`, and is added here.
    func usage(of response: [String: Any]) -> Usage {
        func count(_ u: [String: Any], model: String, declined: Bool, category: String?) -> Usage {
            let server = u["server_tool_use"] as? [String: Any] ?? [:]
            var out = Usage(input: u["input_tokens"] as? Int ?? 0,
                            cacheRead: u["cache_read_input_tokens"] as? Int ?? 0,
                            cacheWrite: u["cache_creation_input_tokens"] as? Int ?? 0,
                            output: u["output_tokens"] as? Int ?? 0,
                            searches: server["web_search_requests"] as? Int ?? 0)
            // Declined before writing anything is free, except in these categories.
            let free = declined && out.output == 0 && !["bio", "frontier_llm", "reasoning_extraction"].contains(category ?? "")
            out.cost = free ? 0 : Pricing.dollars(out, model: model)
            return out
        }
        let u = response["usage"] as? [String: Any] ?? [:]
        var total = count(u, model: answeringModel(response), declined: response["stop_reason"] as? String == "refusal",
                          category: (response["stop_details"] as? [String: Any])?["category"] as? String)
        let attempts = u["iterations"] as? [[String: Any]] ?? []
        guard attempts.contains(where: { $0["type"] as? String == "fallback_message" }) else { return total }
        let handovers = (response["content"] as? [[String: Any]] ?? []).filter { $0["type"] as? String == "fallback" }
        for a in attempts where a["type"] as? String == "message" {
            let name = a["model"] as? String ?? model
            let handover = handovers.first { ($0["from"] as? [String: Any])?["model"] as? String == name }
            total = total + count(a, model: name, declined: true, category: (handover?["trigger"] as? [String: Any])?["category"] as? String)
        }
        return total
    }

    private static func collectSearchResults(_ content: [[String: Any]], into map: inout [String: String]) {
        for block in content where (block["type"] as? String) == "web_search_tool_result" {
            // Success: content is a list of results. Error: content is a single error object.
            guard let results = block["content"] as? [[String: Any]] else { continue }
            for r in results where (r["type"] as? String) == "web_search_result" {
                if let url = r["url"] as? String { map[normalizeURL(url)] = r["title"] as? String ?? url }
            }
        }
    }

    static func normalizeURL(_ s: String) -> String { HTTP.normalizeURL(s) }
}

// MARK: - Credentials

/// Where the API credential comes from, in order:
/// 1. ANTHROPIC_API_KEY in the environment (or the .env file the CLI loads)
/// 2. the key saved in Settings (Keychain), only in the app: the command line never touches the
///    Keychain, because each rebuild changes the ad hoc signature and macOS asks for permission again
/// 3. an `ant auth login` profile, via `ant auth print-credentials --access-token`
actor Credentials {
    static let shared = Credentials()
    /// Set to false by the CLI so test runs never read the Keychain (no permission prompts).
    nonisolated(unsafe) static var useKeychain = true
    /// Unit tests get no credential at all, wherever one is saved: a test that reaches a model call must never spend
    /// money or bring up a Keychain prompt. Decided here, so no test has to remember to turn it off.
    static let isUnitTest = NSClassFromString("XCTestCase") != nil
    enum Credential { case apiKey(String), bearer(String) }

    private var cachedBearer: (token: String, at: Date)?

    func current() async -> Credential? {
        if Self.isUnitTest { return nil }
        if let k = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !k.isEmpty { return .apiKey(k) }
        if Self.useKeychain, let k = Keychain.loadKey(account: Keychain.anthropicAccount), !k.isEmpty { return .apiKey(k) }
        #if os(macOS)
        if let c = cachedBearer, Date().timeIntervalSince(c.at) < 300 { return .bearer(c.token) }
        if let t = Self.antAccessToken() {
            cachedBearer = (t, Date())
            return .bearer(t)
        }
        #endif
        return nil
    }

    func describe() async -> String {
        if Self.isUnitTest { return "none" }
        if ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]?.isEmpty == false { return "ANTHROPIC_API_KEY" }
        if Self.useKeychain, let k = Keychain.loadKey(account: Keychain.anthropicAccount), !k.isEmpty { return "API key from Settings" }
        #if os(macOS)
        if Self.antAccessToken() != nil { return "ant auth login profile" }
        #endif
        return "none"
    }

    #if os(macOS)
    private static func antAccessToken() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = ["/opt/homebrew/bin/ant", "/usr/local/bin/ant", "\(home)/.local/bin/ant", "\(home)/bin/ant"]
        guard let ant = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: ant)
        p.arguments = ["auth", "print-credentials", "--access-token"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        let token = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }
    #endif
}

/// A thread-safe boolean that only ever turns on.
final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}

/// Writes a request with its keys always in the same order. Swift gives a dictionary's keys a new order each time
/// the app starts, and Claude fills in a schema's fields in the order they are sent. When a card's sources came
/// first, Opus often left them empty or kept writing until the reply was cut off.
enum RequestJSON {
    static func data(_ body: [String: Any]) throws -> Data { Data(try text(body).utf8) }

    /// A schema's properties go in the order of its "required" list; every other object's keys are sorted.
    private static func text(_ value: Any, order: [String] = []) throws -> String {
        if let object = value as? [String: Any] {
            let first = order.filter { object[$0] != nil }
            let keys = first + object.keys.filter { !first.contains($0) }.sorted()
            let required = object["required"] as? [String] ?? []
            return "{" + (try keys.map { key in
                try text(key) + ":" + text(object[key]!, order: key == "properties" ? required : [])
            }).joined(separator: ",") + "}"
        }
        if let array = value as? [Any] { return "[" + (try array.map { try text($0) }).joined(separator: ",") + "]" }
        return String(decoding: try JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed), as: UTF8.self)
    }
}
