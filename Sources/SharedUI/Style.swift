import SwiftUI

// One look for both apps: verdicts, claim status, node kinds and speakers read the same on the Mac and the iPhone.
// Rules for changing it: .claude/skills/apple-ui/SKILL.md.

/// The only spacings views use, besides the system's own defaults.
enum Space {
    /// Between lines that belong together: a header and its text, a symbol and its word.
    static let small: CGFloat = 6
    /// Inside a card or panel, and between cards.
    static let medium: CGFloat = 12
    /// Between sections, and the margins of a screen.
    static let large: CGFloat = 16
}

/// The only corner sizes for content (controls and bars keep the system's).
enum Corner {
    static let node: CGFloat = 8
    static let card: CGFloat = 12
}

extension EnvironmentValues {
    /// The language of the session being shown: its cards, map, topic list and recap put their fixed wording in it
    /// (`SessionText`). Set where a session's content begins; everything outside it stays in English.
    @Entry var sessionLanguage: SessionLanguage = .english
}

extension View {
    /// Marks where a session's content begins: its fixed wording is in the session's language from here down, and
    /// a language written from right to left (Urdu) is laid out that way round.
    func sessionLanguage(_ language: SessionLanguage) -> some View { modifier(SessionLanguageScope(language: language)) }
}

private struct SessionLanguageScope: ViewModifier {
    let language: SessionLanguage
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        content
            .environment(\.sessionLanguage, language)
            .environment(\.layoutDirection, language.rightToLeft ? .rightToLeft : direction)
    }
}

extension Animation {
    /// `animation`, or none when the user asked for less motion.
    static func unlessReduced(_ reduceMotion: Bool, _ animation: Animation) -> Animation? { reduceMotion ? nil : animation }
}

extension Verdict {
    var color: Color {
        switch self {
        case .supported: return .green
        case .disputed: return .red
        case .mixed: return .orange
        case .unclear: return .gray
        case .na: return .accentColor
        }
    }

    /// nil for a card with no verdict: it shows its kind's symbol instead.
    var symbol: String? {
        switch self {
        case .supported: return "checkmark.circle.fill"
        case .disputed: return "xmark.circle.fill"
        case .mixed: return "plusminus.circle.fill"
        case .unclear: return "questionmark.circle.fill"
        case .na: return nil
        }
    }
}

extension Card {
    var symbol: String { verdict.symbol ?? kind.symbol }
    /// Answers to your questions are tinted, so they stand apart from unprompted cards.
    var isAnswer: Bool { origin == .direct }
}

/// Where a claim stands, in the recap, the phone's topic list and the map's tags.
enum ClaimStatus: CaseIterable {
    case agreed, contested, unresolved, notExplored

    init?(_ status: String?) {
        switch status {
        case "agreed": self = .agreed
        case "contested": self = .contested
        case "open": self = .unresolved
        default: return nil
        }
    }

    func title(in l: SessionLanguage) -> String {
        switch self {
        case .agreed: return l[.agreed]
        case .contested: return l[.contested]
        case .unresolved: return l[.unresolved]
        case .notExplored: return l[.notExplored]
        }
    }

    var color: Color {
        switch self {
        case .agreed: return .green
        case .contested: return .orange
        case .unresolved: return .blue
        case .notExplored: return .yellow
        }
    }

    var symbol: String {
        switch self {
        case .agreed: return "checkmark.circle.fill"
        case .contested: return "arrow.left.arrow.right.circle.fill"
        case .unresolved: return "questionmark.circle"
        case .notExplored: return "circle.dashed"
        }
    }
}

extension NodeType {
    /// The colour of a node's kind: the map's edge colour and the phone's point symbols.
    var tint: Color {
        switch self {
        case .root: return .accentColor
        case .thread: return .blue
        case .claim: return .primary.opacity(0.5)
        case .pro: return .green
        case .con: return .red
        case .evidence: return .purple
        case .question: return .teal
        case .gap: return .yellow
        }
    }
}

extension Color {
    #if os(macOS)
    static let cardBackground = Color(nsColor: .controlBackgroundColor)
    static let mapBackground = Color(nsColor: .underPageBackgroundColor)
    static let nodeBackground = Color(nsColor: .controlBackgroundColor)
    #else
    static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
    static let mapBackground = Color(uiColor: .systemGroupedBackground)
    static let nodeBackground = Color(uiColor: .secondarySystemGroupedBackground)
    #endif

    /// A steady colour per speaker, keyed on the raw label ("Speaker 1"), so renaming someone keeps their colour.
    static func speaker(_ raw: String) -> Color {
        let palette: [Color] = [.blue, .orange, .green, .purple, .pink, .teal]
        let h = raw.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
        return palette[h % palette.count]
    }
}

extension TranscriptLine {
    /// Time since the session started, as the transcript and the recap show it: 0:04:10.
    func elapsed(since start: Date) -> String {
        let s = max(0, Int(at.timeIntervalSince(start)))
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }
}
