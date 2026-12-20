import SwiftUI

/// Research cards, built to be read in two seconds: the headline and the verdict.
/// Click a card for the detail, what it was about, and the sources.
/// At most `maxVisibleCards` on screen, pinned first, then newest. Unprompted cards fade after
/// `proactiveCardLifetime` seconds (180 by default) unless pinned or among the two newest; answers to direct questions stay until dismissed.
/// Reasoning notes share the column (at most `maxVisibleNotes`, so they never crowd out the evidence).
struct CardsColumn: View {
    @ObservedObject var session: Session
    @AppStorage("maxVisibleCards") private var maxVisible = 4
    @State private var showHistory = false

    private static let maxVisibleNotes = 2

    private var visible: [StackItem] {
        let cards = session.cards.filter { !$0.dismissed }
            .sorted { a, b in a.pinned != b.pinned ? a.pinned : a.createdAt > b.createdAt }
            .prefix(maxVisible)
        let notes = session.notes.filter { !$0.dismissed && (!$0.faded || session.isReview) }.suffix(Self.maxVisibleNotes)
        return StackItem.merged(Array(cards), Array(notes))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Cards").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if !session.cards.isEmpty || !session.notes.isEmpty {
                    Button { showHistory.toggle() } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .buttonStyle(.borderless)
                    .help("All cards and notes (\(session.cards.count + session.notes.count))")
                    .popover(isPresented: $showHistory, arrowEdge: .bottom) { CardHistory(session: session) }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            Divider()
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(session.pendingQuestions, id: \.self) { q in PendingCard(title: "Answering", text: q) }
                    if let claim = session.checkingClaim { PendingCard(title: "Checking", text: claim) }
                    ForEach(visible) { item in
                        Group {
                            switch item {
                            case .card(let card): CardView(card: card, session: session)
                            case .note(let note):
                                ReasoningNoteView(note: note, name: session.displayName) { session.dismissNote(note.id) }
                            }
                        }
                            .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                    }
                    if visible.isEmpty && session.pendingQuestions.isEmpty && session.checkingClaim == nil {
                        EmptyCardsHint()
                    }
                }
                .padding(12)
                .animation(.spring(duration: 0.35), value: visible.map(\.id))
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct CardView: View {
    let card: Card
    @ObservedObject var session: Session
    var startExpanded = false
    /// Shown inside another panel (map inspector, history): no pin or dismiss.
    var inline = false
    @State private var showSources: Bool?
    @State private var hovering = false

    private var sourcesOpen: Bool { showSources ?? startExpanded }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            // Kind and verdict, like a mail header line.
            HStack(spacing: 6) {
                Image(systemName: card.symbol).foregroundStyle(card.verdict.color)
                Text(card.kicker).foregroundStyle(card.verdict.color)
                Spacer(minLength: 4)
                if !inline && (hovering || card.pinned) {
                    Button { session.setPinned(card.id, !card.pinned) } label: {
                        Image(systemName: card.pinned ? "pin.fill" : "pin")
                    }
                    .help(card.pinned ? "Unpin" : "Pin: keep on screen")
                    Button { session.dismiss(card.id) } label: { Image(systemName: "eye.slash") }
                        .help("Hide (it stays under All cards)")
                }
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.borderless)

            if let q = card.question, card.origin == .direct {
                Text("“\(q)”").font(.callout).foregroundStyle(.secondary).lineLimit(3)
            }
            Text(card.headline)
                .font(.system(size: 13.5, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            if !card.detail.isEmpty {
                Text(card.detail)
                    .font(.subheadline)
                    .foregroundStyle(.primary.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if card.confidence == .low {
                Label(Card.unverifiedNote, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(.orange)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let about = card.reLine {
                    Text(about).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 4)
                if !card.sources.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { showSources = !sourcesOpen }
                    } label: {
                        Label("\(card.sources.count) source\(card.sources.count == 1 ? "" : "s")",
                              systemImage: sourcesOpen ? "chevron.down" : "chevron.right")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .fixedSize()
                }
            }
            if sourcesOpen {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(card.sources, id: \.url) { s in
                        HStack(spacing: 5) {
                            Image(systemName: "link").foregroundStyle(.tertiary)
                            if let url = URL(string: s.url) {
                                Link(s.title, destination: url).lineLimit(1).truncationMode(.tail).multilineTextAlignment(.leading)
                            } else {
                                Text(s.title).lineLimit(1)
                            }
                            Text(hostName(s.url)).foregroundStyle(.tertiary).lineLimit(1)
                        }
                        .font(.caption)
                        .help(s.url)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(inline ? 9 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(card.isAnswer ? AnyShapeStyle(Color.accentColor.opacity(0.10)) : AnyShapeStyle(.background))
                .shadow(color: .black.opacity(inline ? 0 : 0.12), radius: 1.5, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
        .overlay(alignment: .leading) {
            // A thin verdict-coloured edge, readable at a glance from across the room.
            UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10, style: .continuous)
                .fill(card.verdict.color)
                .frame(width: 3)
        }
        .onHover { hovering = $0 }
    }
}

/// A card on its way: a question being answered or a claim being checked.
struct PendingCard: View {
    let title: String
    let text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("“\(text)”").font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
    }
}

struct EmptyCardsHint: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No cards yet").font(.headline)
            Text("Theseus checks claims and numbers as you talk. To ask directly, say “Hey Theseus, …”, press ⌃⌥Space, or type in the Ask box.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(.top, 24)
    }
}

struct CardHistory: View {
    @ObservedObject var session: Session
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(StackItem.merged(session.cards, session.notes)) { item in
                    HStack(alignment: .top) {
                        switch item {
                        case .card(let card):
                            CardView(card: card, session: session, inline: true)
                            if card.dismissed {
                                Button("Show") { session.restore(card.id) }.controlSize(.small)
                            }
                        case .note(let note):
                            ReasoningNoteView(note: note, name: session.displayName,
                                              dismiss: note.dismissed ? nil : { session.dismissNote(note.id) })
                            if note.dismissed {
                                Button("Show") { session.restoreNote(note.id) }.controlSize(.small)
                            }
                        }
                    }
                }
            }
            .padding(12)
        }
        .frame(width: 420, height: 520)
    }
}
