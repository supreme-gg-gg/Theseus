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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: ReasoningNote.symbol)
                Text(note.kicker).lineLimit(1)
                Spacer(minLength: 4)
                if let dismiss {
                    Button(action: dismiss) {
                        Image(systemName: "xmark").foregroundStyle(Color.secondary)
                            #if os(iOS)
                            .frame(width: 32, height: 32).contentShape(Rectangle())   // a finger-sized target
                            .padding(.vertical, -10).padding(.trailing, -8)
                            #endif
                    }
                    .buttonStyle(.borderless)
                    .help("Dismiss this suggestion")
                    .accessibilityLabel("Dismiss")
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.reasoning)

            Text(note.headline).font(headlineFont).fixedSize(horizontal: false, vertical: true)
            Text(note.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let other = note.otherQuote { quote("Earlier", other) }
            quote(note.otherQuote == nil ? nil : "Now", note.quote)
        }
        .padding(inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.reasoning.opacity(0.09), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func quote(_ when: String?, _ text: String) -> some View {
        let who = [note.speaker.map(name), when?.lowercased()].compactMap { $0 }.joined(separator: ", ")
        let lead = who.isEmpty ? "" : who.prefix(1).uppercased() + who.dropFirst() + ": "
        return Text("\(lead)“\(text)”").font(.caption).foregroundStyle(.secondary).lineLimit(3)
    }

    #if os(macOS)
    private var headlineFont: Font { .system(size: 13.5, weight: .semibold) }
    private var inset: CGFloat { 10 }
    private var radius: CGFloat { 10 }
    #else
    private var headlineFont: Font { .body.weight(.semibold) }
    private var inset: CGFloat { 12 }
    private var radius: CGFloat { 14 }
    #endif
}

/// On a map node or a point: there is a reasoning note about this. A bubble, where evidence badges are circles.
struct ReasoningBadge: View {
    var body: some View {
        Image(systemName: ReasoningNote.symbol + ".fill")
            .font(.system(size: 13))
            .foregroundStyle(Color.reasoning)
            .help("Reasoning note")
            .accessibilityLabel("Reasoning note")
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
