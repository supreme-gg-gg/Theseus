import SwiftUI

/// Research cards, built to be read in two seconds: the headline and the verdict.
/// Click a card for the detail, what it was about, and the sources.
/// At most `maxVisibleCards` on screen, pinned first, then newest. Unprompted cards fade after
/// `proactiveCardLifetime` seconds unless pinned; answers to direct questions stay until dismissed.
struct CardsColumn: View {
    @ObservedObject var session: Session
    @AppStorage("maxVisibleCards") private var maxVisible = 4
    @State private var showHistory = false

    private var visible: [Card] {
        session.cards.filter { !$0.dismissed }
            .sorted { a, b in a.pinned != b.pinned ? a.pinned : a.createdAt > b.createdAt }
            .prefix(maxVisible).map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Cards").font(.headline)
                Spacer()
                if !session.cards.isEmpty {
                    Button { showHistory.toggle() } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .buttonStyle(.borderless)
                    .help("All cards (\(session.cards.count))")
                    .popover(isPresented: $showHistory, arrowEdge: .bottom) { CardHistory(session: session) }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            Divider()
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(session.pendingQuestions, id: \.self) { q in PendingCard(question: q) }
                    ForEach(visible) { card in
                        CardView(card: card, session: session)
                            .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                    }
                    if visible.isEmpty && session.pendingQuestions.isEmpty {
                        EmptyCardsHint()
                    }
                }
                .padding(12)
                .animation(.spring(duration: 0.35), value: visible.map(\.id))
            }
        }
    }
}

struct CardView: View {
    let card: Card
    @ObservedObject var session: Session
    var startExpanded = false
    /// Shown inside another panel (map inspector, history): no pin or dismiss.
    var inline = false
    @State private var expanded: Bool?

    private var isOpen: Bool { expanded ?? startExpanded }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let q = card.question, card.origin == .direct {
                Label("“\(q)”", systemImage: "person.wave.2")
                    .font(.caption).foregroundStyle(Color.accentColor).lineLimit(isOpen ? 3 : 1)
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: verdictSymbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(verdictColor)
                    .frame(width: 18)
                    .padding(.top, 2)
                Text(card.headline)
                    .font(inline ? .headline : .title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if card.confidence == .low {
                Label("Couldn't verify: treat with care", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold)).foregroundStyle(.orange)
            }
            if isOpen { details }
        }
        .padding(inline ? 10 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10)
            .fill(card.origin == .direct ? Color.accentColor.opacity(0.10) : Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(card.pinned ? Color.accentColor : Color.secondary.opacity(0.22), lineWidth: card.pinned ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { expanded = !isOpen } }
    }

    @ViewBuilder private var details: some View {
        if !card.detail.isEmpty {
            Text(card.detail).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !card.about.isEmpty && card.origin == .proactive {
            Text("About: “\(card.about)”").font(.caption).foregroundStyle(.tertiary)
        }
        VStack(alignment: .leading, spacing: 3) {
            ForEach(card.sources, id: \.url) { s in
                HStack(spacing: 4) {
                    Image(systemName: "link").foregroundStyle(.secondary)
                    if let url = URL(string: s.url) {
                        Link(s.title, destination: url).lineLimit(1)
                    } else {
                        Text(s.title).lineLimit(1)
                    }
                    Text(hostName(s.url)).foregroundStyle(.tertiary).lineLimit(1)
                }
                .font(.caption)
                .help(s.url)
            }
        }
        HStack(spacing: 10) {
            Text("\(card.kind.title) · \(card.confidence.rawValue) confidence").font(.caption2).foregroundStyle(.tertiary)
            Spacer()
            if !inline {
                Button(card.pinned ? "Unpin" : "Pin") { session.setPinned(card.id, !card.pinned) }
                    .help("Pinned cards stay on screen")
                Button("Dismiss") { session.dismiss(card.id) }
            }
        }
        .buttonStyle(.borderless)
        .font(.caption)
    }

    private var verdictSymbol: String {
        switch card.verdict {
        case .supported: return "checkmark.circle.fill"
        case .disputed: return "xmark.circle.fill"
        case .mixed: return "plusminus.circle.fill"
        case .unclear: return "questionmark.circle.fill"
        case .na: return card.kind.symbol
        }
    }

    private var verdictColor: Color {
        switch card.verdict {
        case .supported: return .green
        case .disputed: return .red
        case .mixed: return .orange
        case .unclear: return .gray
        case .na: return .accentColor
        }
    }
}

struct PendingCard: View {
    let question: String
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("“\(question)”").font(.callout).foregroundStyle(.secondary).lineLimit(2)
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
                ForEach(session.cards.reversed()) { card in
                    HStack(alignment: .top) {
                        CardView(card: card, session: session, inline: true)
                        if card.dismissed {
                            Button("Show") { session.restore(card.id) }.controlSize(.small)
                        }
                    }
                }
            }
            .padding(12)
        }
        .frame(width: 420, height: 520)
    }
}
