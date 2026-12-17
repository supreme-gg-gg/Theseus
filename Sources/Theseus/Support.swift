import AppKit
import Carbon.HIToolbox
import Foundation
import Security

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

// MARK: - Global hotkey (works while other apps are frontmost; no Accessibility permission needed)

final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    /// Default: Control-Option-Space.
    init(keyCode: Int = kVK_Space, modifiers: Int = controlKey | optionKey, action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            let me = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { me.action() }
            return noErr
        }, 1, &spec, userData, &handlerRef)
        let id = EventHotKeyID(signature: OSType(0x5448_5345), id: 1) // 'THSE'
        RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}

// MARK: - Small helpers

extension String {
    var wordCount: Int { split(whereSeparator: { $0.isWhitespace }).count }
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

    static func writeJSON<T: Encodable>(_ value: T, to url: URL) {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? e.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func append(_ text: String, to url: URL) {
        let data = Data(text.utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }

    static func appendLine<T: Encodable>(_ value: T, to url: URL) {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        guard var data = try? e.encode(value) else { return }
        data.append(0x0A)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }
}

// MARK: - Speaker-labelled replay files

enum ReplayText {
    /// Splits a replay file into utterances. When most lines start with a short "Name: " label
    /// (a labelled transcript), the label becomes the line's speaker; otherwise lines are kept whole.
    static func utterances(_ text: String) -> [(speaker: String?, text: String)] {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let labelled = lines.map(label)
        let withLabel = labelled.filter { $0.speaker != nil }.count
        guard !lines.isEmpty, Double(withLabel) / Double(lines.count) >= 0.6 else { return lines.map { (nil, $0) } }
        return labelled
    }

    /// "Ben Shapiro: text" -> ("Ben Shapiro", "text"). A label is 1-4 words, starts with a capital
    /// letter and is at most 32 characters.
    private static func label(_ line: String) -> (speaker: String?, text: String) {
        guard let colon = line.firstIndex(of: ":") else { return (nil, line) }
        let name = line[..<colon].trimmingCharacters(in: .whitespaces)
        let words = name.split(separator: " ")
        guard !name.isEmpty, name.count <= 32, (1...4).contains(words.count), name.first?.isUppercase == true,
              !name.contains(where: { ".?!,\"".contains($0) }) else { return (nil, line) }
        let rest = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? (nil, line) : (name, rest)
    }
}
