import Foundation

/// Minimal Claude Messages API client over URLSession (there is no official Swift SDK).
/// Two call shapes:
///  - research(): web search (server-side) + the `show_cards` client tool
///  - structured(): JSON constrained by a schema (structured outputs), used for the argument map
struct ClaudeClient: Sendable {
    typealias ClaudeError = LLMError

    var model: String

    /// Transcript as content blocks, both marked for prompt caching: the older lines (stable for 40 lines),
    /// and the whole transcript so far, so the next call only pays full price for the lines added since.
    static func blocks(_ input: PromptInput) -> [[String: Any]] {
        let cache: [String: Any] = ["type": "ephemeral"]
        guard input.cache else {
            if input.intro.isEmpty && input.stableLines.isEmpty && input.recentLines.isEmpty {
                return [["type": "text", "text": input.task]]
            }
            return [["type": "text", "text": "\(input.intro)\n<transcript>\n\(input.stableLines)\(input.stableLines.isEmpty ? "" : "\n")\(input.recentLines)\n</transcript>"],
                    ["type": "text", "text": input.task]]
        }
        var out: [[String: Any]]
        if !input.stableLines.isEmpty {
            out = [
                ["type": "text", "text": "\(input.intro)\n<transcript>\n\(input.stableLines)", "cache_control": cache],
                ["type": "text", "text": "\(input.recentLines.isEmpty ? "" : input.recentLines + "\n")</transcript>", "cache_control": cache],
            ]
        } else {
            out = [["type": "text", "text": "\(input.intro)\n<transcript>\n\(input.recentLines)\n</transcript>", "cache_control": cache]]
        }
        out.append(["type": "text", "text": input.task])
        return out
    }

    /// Server-side refusal fallback exists for Opus and Sonnet, not Haiku.
    private var supportsFallbacks: Bool { !model.contains("haiku") }

    // MARK: Research (web search + show_cards)

    func research(system: String, input: PromptInput, maxSearches: Int, effort: Effort) async throws -> ResearchResult {
        let userBlocks = Self.blocks(input)
        let tools = [Prompts.webSearchTool(maxUses: maxSearches), Prompts.showCardsTool]
        var messages: [[String: Any]] = [["role": "user", "content": userBlocks]]
        var searched: [String: String] = [:]
        var usage = Usage()
        var container: String?
        var served = model

        // Resume `pause_turn` (the server-side tool loop hit its limit) a few times at most.
        for _ in 0..<4 {
            var body = baseBody(system: system, effort: effort)
            body["tools"] = tools
            body["tool_choice"] = ["type": "auto"]
            body["messages"] = messages
            if let container { body["container"] = container }

            let response = try await send(body)
            served = answeringModel(response)
            usage = usage + Self.usage(of: response)
            if let c = response["container"] as? [String: Any], let id = c["id"] as? String { container = id }

            let content = response["content"] as? [[String: Any]] ?? []
            Self.collectSearchResults(content, into: &searched)

            let stop = response["stop_reason"] as? String
            if stop == "refusal" { throw ClaudeError(kind: .refusal, message: "Claude declined this request.") }

            if let call = content.first(where: { ($0["type"] as? String) == "tool_use" && ($0["name"] as? String) == "show_cards" }),
               let input = call["input"] {
                let data = try? JSONSerialization.data(withJSONObject: input)
                return ResearchResult(cardsJSON: data, searchedURLs: searched, usage: usage, finished: true, model: served)
            }
            if stop == "pause_turn" {
                messages.append(["role": "assistant", "content": content])
                continue
            }
            break   // max_tokens, or the turn ended without calling show_cards
        }
        return ResearchResult(cardsJSON: nil, searchedURLs: searched, usage: usage, finished: false, model: served)
    }

    /// The model named in a response, as the requested id when it is the same model (the API may add a date).
    private func answeringModel(_ response: [String: Any]) -> String {
        guard let m = response["model"] as? String, !m.isEmpty else { return model }
        return m.hasPrefix(model) ? model : m
    }

    // MARK: Structured JSON output

    /// Returns the JSON text, the usage and the model that answered.
    func structured(system: String, input: PromptInput, schema: [String: Any], effort: Effort) async throws -> (Data, Usage, String) {
        let userBlocks = Self.blocks(input)
        var body = baseBody(system: system, effort: effort)
        body["output_config"] = ["effort": effort.rawValue, "format": ["type": "json_schema", "schema": schema] as [String: Any]] as [String: Any]
        body["messages"] = [["role": "user", "content": userBlocks]]

        let response = try await send(body)
        let stop = response["stop_reason"] as? String
        if stop == "refusal" { throw ClaudeError(kind: .refusal, message: "Claude declined this request.") }
        if stop == "max_tokens" { throw ClaudeError(kind: .format, message: "The map was cut off (max_tokens).") }
        let text = (response["content"] as? [[String: Any]] ?? [])
            .filter { ($0["type"] as? String) == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        return (Data(text.utf8), Self.usage(of: response), answeringModel(response))
    }

    // MARK: Plumbing

    private func baseBody(system: String, effort: Effort) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            // Thinking is always on for Opus 5.5 (adaptive); effort controls depth and latency.
            "output_config": ["effort": effort.rawValue],
            "system": [["type": "text", "text": system, "cache_control": ["type": "ephemeral"]] as [String: Any]],
        ]
        // Server-side refusal fallback (beta): if a safety classifier declines,
        // the API retries on a fallback model inside the same call.
        if supportsFallbacks { body["fallbacks"] = "default" }
        return body
    }

    private func send(_ body: [String: Any]) async throws -> [String: Any] {
        guard let cred = await Credentials.shared.current() else {
            throw ClaudeError(kind: .noCredentials, message: "No Claude API key. Add one in Settings (⌘,) or set ANTHROPIC_API_KEY.")
        }
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        if body["fallbacks"] != nil {
            request.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        }
        switch cred {
        case .apiKey(let k): request.setValue(k, forHTTPHeaderField: "x-api-key")
        case .bearer(let t): request.setValue("Bearer \(t)", forHTTPHeaderField: "authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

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
                if attempt < 3 { try await Task.sleep(nanoseconds: 2_000_000_000); continue }
                throw ClaudeError(kind: .network, message: "Can't reach the Claude API: \(error.localizedDescription)")
            }
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if (200..<300).contains(http.statusCode) {
                // Debug: THESEUS_LOG_USAGE=<file> appends each call's model, tool count and usage (no content, no key).
                if let path = ProcessInfo.processInfo.environment["THESEUS_LOG_USAGE"],
                   let u = json["usage"], let line = try? JSONSerialization.data(withJSONObject: [
                       "model": body["model"] ?? "", "tools": (body["tools"] as? [Any])?.count ?? 0,
                       "system_chars": ((body["system"] as? [[String: Any]])?.first?["text"] as? String)?.count ?? 0,
                       "usage": u]) {
                    if let h = FileHandle(forWritingAtPath: path) ?? { FileManager.default.createFile(atPath: path, contents: nil); return FileHandle(forWritingAtPath: path) }() {
                        h.seekToEndOfFile(); h.write(line + Data("\n".utf8)); try? h.close()
                    }
                }
                return json
            }

            let message = ((json["error"] as? [String: Any])?["message"] as? String) ?? "HTTP \(http.statusCode)"
            // If this account or model doesn't accept the refusal-fallback beta, drop it and retry once.
            if http.statusCode == 400, message.lowercased().contains("fallback"), body["fallbacks"] != nil {
                var stripped = body
                stripped.removeValue(forKey: "fallbacks")
                NSLog("[Theseus] Retrying without server-side fallbacks: %@", message)
                return try await send(stripped)
            }
            let retryable = [408, 429, 500, 502, 503, 504, 529].contains(http.statusCode)
            if retryable && attempt < 3 {
                let retryAfter = Double(http.value(forHTTPHeaderField: "retry-after") ?? "") ?? Double(attempt * 3)
                try await Task.sleep(nanoseconds: UInt64(min(retryAfter, 20) * 1_000_000_000))
                continue
            }
            switch http.statusCode {
            case 401, 403: throw ClaudeError(kind: .auth, message: "Claude rejected the credentials: \(message)")
            case 429: throw ClaudeError(kind: .rateLimit, message: "Rate limited: \(message)")
            default: throw ClaudeError(kind: .api, message: "Claude API error \(http.statusCode): \(message)")
            }
        }
    }

    private static func usage(of response: [String: Any]) -> Usage {
        let u = response["usage"] as? [String: Any] ?? [:]
        let server = u["server_tool_use"] as? [String: Any] ?? [:]
        return Usage(input: u["input_tokens"] as? Int ?? 0,
                     cacheRead: u["cache_read_input_tokens"] as? Int ?? 0,
                     cacheWrite: u["cache_creation_input_tokens"] as? Int ?? 0,
                     output: u["output_tokens"] as? Int ?? 0,
                     searches: server["web_search_requests"] as? Int ?? 0)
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
    enum Credential { case apiKey(String), bearer(String) }

    private var cachedBearer: (token: String, at: Date)?

    func current() async -> Credential? {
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
