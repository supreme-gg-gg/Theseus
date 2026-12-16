import Foundation

/// Gemini API client over URLSession (REST, v1beta generateContent).
///  - research(): Grounding with Google Search + JSON output in the cards schema.
///    Sources come from the grounding metadata (the pages Google Search actually returned),
///    resolved from Google's redirect links to the real URLs.
///  - structured(): JSON output constrained by a schema (the argument map).
/// Gemini caches repeated prompt prefixes implicitly, so the transcript goes first.
struct GeminiClient: ResearchModel {
    static let defaultModel = "gemini-3.8-flash"

    var model: String
    var provider: Provider { .gemini }

    // MARK: Research

    func research(system: String, input: PromptInput, maxSearches: Int, effort: Effort) async throws -> ResearchResult {
        var body = baseBody(system: system, input: input, effort: effort)
        body["tools"] = [["google_search": [String: Any]()]]
        var gen = body["generationConfig"] as! [String: Any]
        gen["responseMimeType"] = "application/json"
        gen["responseJsonSchema"] = Prompts.cardsSchema
        body["generationConfig"] = gen

        let response = try await send(body)
        let usage = Self.usage(of: response)
        let candidate = (response["candidates"] as? [[String: Any]])?.first ?? [:]
        try Self.checkFinish(candidate)
        let text = Self.text(of: candidate)
        guard let data = Self.extractJSON(text),
              var obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ResearchResult(cardsJSON: nil, searchedURLs: [:], usage: usage)
            }
            throw LLMError(kind: .format, message: "Gemini's cards weren't valid JSON.")
        }

        // Real search results this turn, resolved to their actual URLs.
        let grounding = candidate["groundingMetadata"] as? [String: Any] ?? [:]
        let chunks = (grounding["groundingChunks"] as? [[String: Any]] ?? []).compactMap { $0["web"] as? [String: Any] }
        let resolved = await Self.resolve(chunks.compactMap { $0["uri"] as? String })
        var sources: [(title: String, url: String)] = []
        for web in chunks {
            guard let uri = web["uri"] as? String else { continue }
            let url = resolved[uri] ?? uri
            sources.append((title: (web["title"] as? String) ?? hostName(url), url: url))
        }
        // Rank by how many grounded statements cite each chunk.
        var cites = [Int: Int]()
        for s in grounding["groundingSupports"] as? [[String: Any]] ?? [] {
            for i in s["groundingChunkIndices"] as? [Int] ?? [] { cites[i, default: 0] += 1 }
        }
        let ranked = sources.indices.sorted { (cites[$0] ?? 0) > (cites[$1] ?? 0) }.map { sources[$0] }
        var searched: [String: String] = [:]
        for s in ranked { searched[HTTP.normalizeURL(s.url)] = s.title }

        // The model can't see the result URLs, so attach the grounded sources to the card(s):
        // keep any URL the model gave that matches a real result, then fill from the ranked results.
        if var cards = obj["cards"] as? [[String: Any]] {
            for i in cards.indices {
                var out: [[String: String]] = []
                for s in cards[i]["sources"] as? [[String: Any]] ?? [] {
                    if let u = s["url"] as? String, searched[HTTP.normalizeURL(u)] != nil {
                        out.append(["title": (s["title"] as? String) ?? hostName(u), "url": u])
                    }
                }
                for s in ranked where out.count < 3 && !out.contains(where: { $0["url"] == s.url }) {
                    out.append(["title": Self.betterTitle(s.title, url: s.url), "url": s.url])
                }
                cards[i]["sources"] = out
            }
            obj["cards"] = cards
        }
        let fixed = try? JSONSerialization.data(withJSONObject: obj)
        return ResearchResult(cardsJSON: fixed, searchedURLs: searched, usage: usage)
    }

    // MARK: Structured JSON

    func structured(system: String, input: PromptInput, schema: [String: Any], effort: Effort) async throws -> (Data, Usage) {
        var body = baseBody(system: system, input: input, effort: effort)
        var gen = body["generationConfig"] as! [String: Any]
        gen["responseMimeType"] = "application/json"
        gen["responseJsonSchema"] = schema
        body["generationConfig"] = gen
        let response = try await send(body)
        let candidate = (response["candidates"] as? [[String: Any]])?.first ?? [:]
        try Self.checkFinish(candidate)
        let text = Self.text(of: candidate)
        guard let data = Self.extractJSON(text) else {
            throw LLMError(kind: .format, message: "Gemini returned no JSON for the map.")
        }
        return (data, Self.usage(of: response))
    }

    // MARK: Plumbing

    private func baseBody(system: String, input: PromptInput, effort: Effort) -> [String: Any] {
        let transcript = [input.stableLines, input.recentLines].filter { !$0.isEmpty }.joined(separator: "\n")
        return [
            "systemInstruction": ["parts": [["text": system]]],
            "contents": [[
                "role": "user",
                "parts": [
                    ["text": "\(input.intro)\n<transcript>\n\(transcript)\n</transcript>"],
                    ["text": input.task],
                ],
            ] as [String: Any]],
            "generationConfig": [
                "maxOutputTokens": 16000,
                "thinkingConfig": ["thinkingLevel": effort.rawValue],
            ] as [String: Any],
        ]
    }

    private func send(_ body: [String: Any]) async throws -> [String: Any] {
        guard let key = APIKeys.gemini() else {
            throw LLMError(kind: .noCredentials, message: "No Gemini API key. Add one in Settings (⌘,) or set GEMINI_API_KEY.")
        }
        var request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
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
                if attempt < 4 { try await HTTP.sleep(Double(attempt) * 2); continue }
                throw LLMError(kind: .network, message: "Can't reach the Gemini API: \(error.localizedDescription)")
            }
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if (200..<300).contains(http.statusCode) { return json }
            let message = ((json["error"] as? [String: Any])?["message"] as? String) ?? "HTTP \(http.statusCode)"
            // Gemini sometimes answers 404 with an empty body, or 503 "high demand": both pass quickly.
            let transient = [500, 502, 503, 504].contains(http.statusCode) || (http.statusCode == 404 && data.isEmpty)
            let quota = http.statusCode == 429
            if (transient || quota) && attempt < 4 {
                try await HTTP.sleep(Double(attempt) * (quota ? 5 : 2))
                continue
            }
            switch http.statusCode {
            case 401, 403: throw LLMError(kind: .auth, message: "Gemini rejected the API key: \(message)")
            case 400 where message.lowercased().contains("api key"):
                throw LLMError(kind: .auth, message: "Gemini rejected the API key: \(message)")
            case 429: throw LLMError(kind: .rateLimit, message: "Gemini quota or rate limit: \(message)")
            default: throw LLMError(kind: .api, message: "Gemini API error \(http.statusCode): \(message)")
            }
        }
    }

    private static func checkFinish(_ candidate: [String: Any]) throws {
        switch candidate["finishReason"] as? String {
        case "SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII", "RECITATION":
            throw LLMError(kind: .refusal, message: "Gemini declined this request (\(candidate["finishReason"]!)).")
        case "MAX_TOKENS":
            throw LLMError(kind: .format, message: "Gemini's answer was cut off (max tokens).")
        default: break
        }
    }

    private static func text(of candidate: [String: Any]) -> String {
        let parts = (candidate["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
        return parts.filter { ($0["thought"] as? Bool) != true }.compactMap { $0["text"] as? String }.joined()
    }

    /// The JSON object in the text, tolerating a ```json fence or stray prose around it.
    private static func extractJSON(_ text: String) -> Data? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let d = t.data(using: .utf8), (try? JSONSerialization.jsonObject(with: d)) != nil { return d }
        guard let a = t.firstIndex(of: "{"), let b = t.lastIndex(of: "}"), a < b else { return nil }
        let d = Data(t[a...b].utf8)
        return (try? JSONSerialization.jsonObject(with: d)) != nil ? d : nil
    }

    private static func usage(of response: [String: Any]) -> Usage {
        let u = response["usageMetadata"] as? [String: Any] ?? [:]
        let prompt = u["promptTokenCount"] as? Int ?? 0
        let cached = u["cachedContentTokenCount"] as? Int ?? 0
        let out = (u["candidatesTokenCount"] as? Int ?? 0) + (u["thoughtsTokenCount"] as? Int ?? 0)
        return Usage(input: max(0, prompt - cached), cacheRead: cached, output: out)
    }

    /// Grounding titles are often just a domain; keep them short and readable.
    private static func betterTitle(_ title: String, url: String) -> String {
        title.isEmpty ? hostName(url) : title
    }

    /// Google returns grounding links as redirects (vertexaisearch.cloud.google.com/grounding-api-redirect/…).
    /// Follow each one once to get the page's real URL.
    private static func resolve(_ uris: [String]) async -> [String: String] {
        await withTaskGroup(of: (String, String?).self) { group in
            for uri in Set(uris) {
                group.addTask {
                    guard uri.contains("grounding-api-redirect"), let url = URL(string: uri) else { return (uri, nil) }
                    var req = URLRequest(url: url)
                    req.httpMethod = "HEAD"
                    req.timeoutInterval = 8
                    let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
                    defer { session.finishTasksAndInvalidate() }
                    guard let (_, r) = try? await session.data(for: req), let http = r as? HTTPURLResponse,
                          let loc = http.value(forHTTPHeaderField: "location") else { return (uri, nil) }
                    return (uri, loc)
                }
            }
            var out: [String: String] = [:]
            for await (k, v) in group { if let v { out[k] = v } }
            return out
        }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}
