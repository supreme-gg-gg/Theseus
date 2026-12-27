import SwiftUI

// Reasoning notes look the same on both apps, and unlike a research card: tinted, no verdict edge, and
// always with a Dismiss button, because a note is a suggestion and not a checked fact.

extension Color {
    /// Used for nothing else, so it reads as "reasoning" on a card and on the map.
    static let reasoning = Color.purple
}

struct ReasoningNoteView: View {
    let note: ReasoningNote
    /// The name shown for a raw speaker label.
    var name: (String) -> String = { $0 }
    /// nil where there is nothing to dismiss (a note that was already dismissed, in the history).
    var dismiss: (() -> Void)?
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            HStack(spacing: Space.small) {
                Label { Text(note.kicker(in: language)).foregroundStyle(.secondary) } icon: {
                    Image(systemName: ReasoningNote.symbol).foregroundStyle(Color.reasoning)
                }
                .labelStyle(.symbolAndText)
                .lineLimit(1)
                Spacer(minLength: 0)
                if let dismiss {
                    Button(action: dismiss) {
                        Label("Dismiss", systemImage: "xmark").labelStyle(.iconOnly)
                            #if os(iOS)
                            .frame(width: 44, height: 44).contentShape(Rectangle())   // a finger-sized target
                            .padding(-Space.medium)
                            #endif
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Dismiss this suggestion")
                }
            }
            .font(.caption.weight(.semibold))

            Text(note.headline).font(.headline).fixedSize(horizontal: false, vertical: true)
            Text(note.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let other = note.otherQuote { quote(language[.earlier], other) }
            quote(note.otherQuote == nil ? nil : language[.now], note.quote)
        }
        .padding(Space.medium)
        .padding(.leading, 3)   // lines up with the cards' text, which sits past their edge
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.reasoning.opacity(0.09))
        .background(Color.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func quote(_ when: String?, _ text: String) -> some View {
        let who = [note.speaker.map(name), when?.lowercased()].compactMap { $0 }.joined(separator: language[.comma])
        let lead = who.isEmpty ? "" : who.prefix(1).uppercased() + who.dropFirst() + language[.colon]
        return Text(lead + language.quoted(text)).font(.caption).foregroundStyle(.secondary).lineLimit(3)
    }
}

/// On a map node or a point: there is a reasoning note about this. A bubble, where evidence badges are circles.
struct ReasoningBadge: View {
    @Environment(\.sessionLanguage) private var language
    var body: some View {
        Image(systemName: ReasoningNote.symbol + ".fill")
            .font(.subheadline)
            .foregroundStyle(Color.reasoning)
            .help(language[.reasoningNote])
            .accessibilityLabel(language[.reasoningNote])
    }
}

/// Cards and notes share one column, newest first.
enum StackItem: Identifiable {
    case card(Card), note(ReasoningNote)

    var id: String {
        switch self { case .card(let c): return c.id; case .note(let n): return n.id }
    }
    private var at: Date {
        switch self { case .card(let c): return c.createdAt; case .note(let n): return n.createdAt }
    }
    private var pinned: Bool { if case .card(let c) = self { return c.pinned } else { return false } }

    static func merged(_ cards: [Card], _ notes: [ReasoningNote]) -> [StackItem] {
        (cards.map(StackItem.card) + notes.map(StackItem.note))
            .sorted { a, b in a.pinned != b.pinned ? a.pinned : a.at > b.at }
    }
}
