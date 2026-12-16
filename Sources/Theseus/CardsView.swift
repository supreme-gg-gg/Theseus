import SwiftUI

/// Research cards. Glanceable: big headline, verdict, confidence, sources.
/// Defaults (see README): at most `maxVisibleCards` on screen, pinned first, then newest.
/// Proactive cards fade out after `proactiveCardLifetime` seconds unless pinned;
/// answers to direct questions stay until dismissed.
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
                Text("Research").font(.headline)
                Spacer()
                Button {
                    showHistory.toggle()
                } label: {
                    Label("All cards (\(session.cards.count))", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.borderless)
                .popover(isPresented: $showHistory, arrowEdge: .bottom) { CardHistory(session: session) }
            }
            .padding(12)
            Divider()
            ScrollView {
                VStack(spacing: 12) {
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
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                originBadge
                Label(card.kind.title, systemImage: card.kind.symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !compact {
                    Button { session.setPinned(card.id, !card.pinned) } label: {
                        Image(systemName: card.pinned ? "pin.fill" : "pin")
                    }
                    .buttonStyle(.borderless)
                    .help(card.pinned ? "Unpin" : "Pin (keeps it on screen)")
                    Button { session.dismiss(card.id) } label: { Image(systemName: "xmark") }
                        .buttonStyle(.borderless)
                        .help("Dismiss")
                }
            }

            if let q = card.question, card.origin == .direct {
                Text("“\(q)”").font(.callout.italic()).foregroundStyle(.secondary).lineLimit(2)
            }

            Text(card.headline)
                .font(compact ? .headline : .title2.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)

            if !card.detail.isEmpty {
                Text(card.detail)
                    .font(compact ? .caption : .body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                if card.verdict != .na { VerdictPill(verdict: card.verdict) }
                ConfidencePill(confidence: card.confidence)
                Spacer()
            }

            if !card.about.isEmpty && card.origin == .proactive {
                Text("re: “\(card.about)”").font(.caption).foregroundStyle(.tertiary).lineLimit(2)
            }

            if card.sources.isEmpty {
                Label("No source found", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(card.sources, id: \.url) { s in
                        HStack(spacing: 4) {
                            Image(systemName: s.fromSearch ? "link" : "exclamationmark.triangle")
                                .foregroundStyle(s.fromSearch ? Color.secondary : Color.orange)
                            if let url = URL(string: s.url) {
                                Link(s.title, destination: url).lineLimit(1)
                            } else {
                                Text(s.title).lineLimit(1)
                            }
                            Text(hostName(s.url)).foregroundStyle(.tertiary).lineLimit(1)
                        }
                        .font(.caption)
                        .help(s.fromSearch ? s.url : "\(s.url)\nThis link did not come from a web search in this turn: check it.")
                    }
                }
            }
        }
        .padding(compact ? 10 : 14)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(card.origin == .direct ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(borderColor, style: StrokeStyle(lineWidth: card.pinned ? 2.5 : 1.5,
                                                              dash: card.confidence == .low ? [6, 4] : []))
        )
    }

    private var borderColor: Color {
        if card.confidence == .low { return .orange }
        if card.origin == .direct { return .accentColor }
        return Color.secondary.opacity(0.3)
    }

    @ViewBuilder private var originBadge: some View {
        if card.origin == .direct {
            Text("YOU ASKED")
                .font(.caption2.weight(.heavy))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(Color.accentColor))
                .foregroundStyle(.white)
        } else {
            Text("THESEUS NOTICED")
                .font(.caption2.weight(.heavy))
                .padding(.horizontal, 6).padding(.vertical, 2)
                .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.6)))
                .foregroundStyle(.secondary)
        }
    }
}

struct VerdictPill: View {
    let verdict: Verdict
    var body: some View {
        let (text, color, icon): (String, Color, String) = {
            switch verdict {
            case .supported: return ("Supported", .green, "checkmark.circle.fill")
            case .disputed: return ("Disputed", .red, "xmark.circle.fill")
            case .mixed: return ("Mixed evidence", .orange, "plusminus.circle.fill")
            case .unclear: return ("Unclear", .gray, "questionmark.circle.fill")
            case .na: return ("", .gray, "")
            }
        }()
        return Label(text, systemImage: icon)
            .font(.caption.weight(.bold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.18)))
            .foregroundStyle(color)
    }
}

struct ConfidencePill: View {
    let confidence: Confidence
    var body: some View {
        Group {
            switch confidence {
            case .high: Text("High confidence").foregroundStyle(.secondary)
            case .medium: Text("Medium confidence").foregroundStyle(.secondary)
            case .low: Label("Low confidence · verify", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
        .font(.caption.weight(.semibold))
    }
}

struct PendingCard: View {
    let question: String
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text("Researching your question").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("“\(question)”").font(.callout).lineLimit(2)
            }
            Spacer()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
    }
}

struct EmptyCardsHint: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No cards yet").font(.headline)
            Text("Theseus checks claims and numbers as you talk. To ask directly, say “Hey Theseus, …”, press ⌃⌥Space and speak, or type in the Ask box.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(.top, 30)
    }
}

struct CardHistory: View {
    @ObservedObject var session: Session
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if session.cards.isEmpty { Text("No cards yet.").foregroundStyle(.secondary) }
                ForEach(session.cards.reversed()) { card in
                    HStack(alignment: .top) {
                        CardView(card: card, session: session, compact: true)
                        if card.dismissed {
                            Button("Show") { session.restore(card.id) }.controlSize(.small)
                        }
                    }
                }
            }
            .padding(12)
        }
        .frame(width: 440, height: 560)
    }
}
