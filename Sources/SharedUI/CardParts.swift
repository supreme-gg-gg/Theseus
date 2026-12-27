import SwiftUI

// The parts of a card both apps share. Each app lays out its own card (`CardView` on the Mac, `PhoneCardView`)
// from these, so the two read the same.

/// The header line: "Fact check · Supported". The colour is on the symbol; the words stay readable.
struct CardKicker: View {
    let card: Card
    @Environment(\.sessionLanguage) private var language
    var body: some View {
        Label { Text(card.kicker(in: language)).foregroundStyle(.secondary) } icon: {
            Image(systemName: card.symbol).foregroundStyle(card.verdict.color)
        }
        .labelStyle(.symbolAndText)
        .font(.caption.weight(.semibold))
    }
}

/// How far to trust a card with no good source: a warning, or a quiet note when it was general knowledge.
/// Nothing on other cards.
struct TrustLabel: View {
    let card: Card
    @Environment(\.sessionLanguage) private var language
    var body: some View {
        // Low confidence: only answers to questions can be. Without a search: it was general knowledge.
        if card.unsearched == true {
            Label(language[.noWebSearch], systemImage: "text.book.closed")
                .labelStyle(.symbolAndText)
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if card.confidence == .low {
            Label { Text(language[.couldntVerify]) } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            .labelStyle(.symbolAndText)
            .font(.caption.weight(.semibold))
        }
    }
}

/// Something went wrong: red symbol, plain words.
struct ErrorLabel: View {
    let text: String
    var body: some View {
        Label { Text(text) } icon: { Image(systemName: "xmark.octagon.fill").foregroundStyle(.red) }
            .labelStyle(.symbolAndText)
            .font(.footnote)
    }
}

/// Where a claim stands: a coloured symbol and a plain word.
struct StatusLabel: View {
    let status: ClaimStatus
    @Environment(\.sessionLanguage) private var language
    var body: some View {
        Label { Text(status.title(in: language)).foregroundStyle(.secondary) } icon: {
            Image(systemName: status.symbol).foregroundStyle(status.color)
        }
        .labelStyle(.symbolAndText)
    }
}

/// "Tangent" or "Off track" beside a topic's name; nothing when it is on track.
struct DriftLabel: View {
    let drift: Drift
    @Environment(\.sessionLanguage) private var language
    var body: some View {
        if drift != .onTrack {
            Label { Text(language[drift == .tangent ? .tangent : .offTrack]).foregroundStyle(.secondary) } icon: {
                Image(systemName: "arrow.triangle.branch").foregroundStyle(.orange)
            }
            .labelStyle(.symbolAndText)
            .font(.caption)
        }
    }
}

/// A symbol and its word close together, on one baseline: a label inside content rather than in a list or menu.
struct SymbolAndTextLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            configuration.icon.accessibilityHidden(true)
            configuration.title
        }
    }
}

extension LabelStyle where Self == SymbolAndTextLabelStyle {
    static var symbolAndText: SymbolAndTextLabelStyle { .init() }
}

/// A card on its way: a question being answered or a claim being checked.
struct PendingCard: View {
    let title: String
    let text: String
    @Environment(\.sessionLanguage) private var language
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.semibold))
                Text(language.quoted(text)).font(.subheadline).lineLimit(2)
            }
            .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(Space.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
                .strokeBorder(.separator, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// The card's surface: its background (tinted for an answer), a thin verdict-coloured edge and the corners.
    func cardFrame(_ card: Card) -> some View {
        let shape = RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
        return padding(Space.medium)
            .padding(.leading, 3)   // the edge
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(card.isAnswer ? Color.accentColor.opacity(0.10) : .clear)
            .background(Color.cardBackground)
            .overlay(alignment: .leading) { Rectangle().fill(card.verdict.color).frame(width: 3) }
            .clipShape(shape)
            #if os(macOS)
            .overlay { shape.strokeBorder(.separator) }
            #endif
            .contentShape(shape)
    }
}
