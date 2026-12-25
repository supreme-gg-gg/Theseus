import Foundation
import Security

// Shared by the Mac and iPhone apps: no AppKit or UIKit here.

// MARK: - Keychain (API key storage)

enum Keychain {
    private static let service = "app.theseus.mvp"
    static let anthropicAccount = "anthropic-api-key"

    static func saveKey(_ key: String, account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(trimmed.utf8)
        #if os(iOS)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        #endif
        SecItemAdd(add as CFDictionary, nil)
    }

    static func loadKey(account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

func hostName(_ url: String) -> String {
    (URL(string: url)?.host ?? url).replacingOccurrences(of: "www.", with: "")
}

enum Files {
    static func readJSON<T: Decodable>(_ url: URL, as: T.Type) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try? d.decode(T.self, from: data)
    }

    /// Writes atomically. Returns false if the value couldn't be encoded or written.
    @discardableResult
    static func writeJSON<T: Encodable>(_ value: T, to url: URL) -> Bool {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? e.encode(value) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    /// Appends to the file, creating it if needed. Returns false if the write failed.
    @discardableResult
    static func append(_ text: String, to url: URL) -> Bool {
        append(Data(text.utf8), to: url)
    }

    /// Appends one JSON line. Returns false if the value couldn't be encoded or written.
    @discardableResult
    static func appendLine<T: Encodable>(_ value: T, to url: URL) -> Bool {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        guard var data = try? e.encode(value) else { return false }
        data.append(0x0A)
        return append(data, to: url)
    }

    private static func append(_ data: Data, to url: URL) -> Bool {
        guard let h = try? FileHandle(forWritingTo: url) else { return (try? data.write(to: url)) != nil }
        defer { try? h.close() }
        do {
            _ = try h.seekToEnd()
            try h.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }
}

// MARK: - Speaker-labelled replay files

enum ReplayText {
    /// A line that starts with this is a question asked with the Ask button (or typed), not something said in passing.
    static let askMark = "[ask]"

    /// Splits a replay file into utterances. When most lines start with a short "Name: " label
    /// (a labelled transcript), the label becomes the line's speaker; otherwise lines are kept whole.
    static func utterances(_ text: String) -> [(speaker: String?, text: String, ask: Bool)] {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let asked = lines.map { $0.hasPrefix(askMark) }
        let said = lines.map { $0.hasPrefix(askMark) ? String($0.dropFirst(askMark.count)).trimmingCharacters(in: .whitespaces) : $0 }
        let labelled = said.map(label)
        let withLabel = labelled.filter { $0.speaker != nil }.count
        guard !lines.isEmpty, Double(withLabel) / Double(lines.count) >= 0.6 else { return zip(said, asked).map { (nil, $0, $1) } }
        return zip(labelled, asked).map { ($0.speaker, $0.text, $1) }
    }

    /// "Ben Shapiro: text" -> ("Ben Shapiro", "text"). A label is 1-4 words, starts with a capital letter (or a
    /// letter of a script that has none, as in "主持人：" or "राहुल:") and is at most 32 characters.
    private static func label(_ line: String) -> (speaker: String?, text: String) {
        guard let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else { return (nil, line) }
        let name = line[..<colon].trimmingCharacters(in: .whitespaces)
        let words = name.split(separator: " ")
        // A script without capitals ("राहुल:", "민수:", "احمد:"). Where it has no spaces either, a name is short:
        // "我觉得有三点：…" is a sentence, not a speaker.
        let caseless = name.first.map { $0.isLetter && !$0.isCased } ?? false
        guard !name.isEmpty, name.count <= (name.first?.isUnspaced == true ? 8 : 32), (1...4).contains(words.count),
              name.first?.isUppercase == true || caseless,
              !name.contains(where: { ".?!,\"。？！，،؟۔।".contains($0) }) else { return (nil, line) }
        let rest = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? (nil, line) : (name, rest)
    }
}
