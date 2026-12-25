import SwiftUI

/// One research card: what kind, the headline, a short detail and the verdict. Tap for sources.
/// Same content and wording as the Mac's card (`CardView`), laid out for the phone.
struct PhoneCardView: View {
    var card: Card
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            CardKicker(card: card)
            if let q = card.question {
                Text(language.quoted(q)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Text(language.shown(card.headline)).font(.headline).fixedSize(horizontal: false, vertical: true)
            if !card.detail.isEmpty {
                Text(language.shown(card.detail)).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
            }
            TrustLabel(card: card)
            if let about = card.reLine(in: language) {
                Text(about).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            MomentNames(moments: card.moments ?? [])
            if let s = card.sources.first {
                Label(card.sources.count > 1 ? "\(s.title) +\(card.sources.count - 1)" : s.title, systemImage: "link")
                    .font(.caption)
                    .foregroundStyle(.tint)
                    .lineLimit(1)
            }
        }
        .multilineTextAlignment(.leading)
        .cardFrame(card)
    }
}

/// "Ep 2 · 14:20, Ep 5 · 3:10": where in earlier sessions the card comes from.
private struct MomentNames: View {
    let moments: [Moment]
    @Environment(\.sessionLanguage) private var language
    var body: some View {
        if !moments.isEmpty {
            Label(moments.map { $0.label(in: language) }.joined(separator: ", "), systemImage: "text.quote")
                .labelStyle(.symbolAndText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

struct CardDetailView: View {
    var card: Card
    /// Hides the card from the live chat; nil after the chat.
    var hide: ((String) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: Space.small) {
                        CardKicker(card: card)
                        if let q = card.question {
                            Text(language.quoted(q)).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Text(language.shown(card.headline)).font(.title3.weight(.semibold))
                        Text(language.shown(card.detail)).font(.body)
                        TrustLabel(card: card)
                        if let about = card.reLine(in: language) {
                            Text(about).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                // Projects are on the Mac: a card made there shows where it comes from, without a way to open it.
                if let moments = card.moments, !moments.isEmpty {
                    Section(language[.earlierSessions]) {
                        ForEach(moments) { m in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(m.speaker.map { "\($0): " } ?? "")\(language.quoted(m.quote))").font(.subheadline)
                                Text("\(m.title) · \(Moment.time(m.seconds))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !card.sources.isEmpty {
                    Section(language[.sourcesHeading]) {
                        ForEach(card.sources, id: \.url) { s in
                            if let url = URL(string: s.url) {
                                Link(destination: url) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.title).font(.subheadline)
                                        Text(hostName(s.url)).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
                Section {
                    if card.unsearched != true { LabeledContent(language[.confidence], value: card.confidence.title(in: language)) }
                    LabeledContent(language[.time], value: card.createdAt.formatted(language.dated(Date.FormatStyle(date: .omitted, time: .shortened))))
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let hide {
                    ToolbarItem(placement: .cancellationAction) { Button("Hide") { hide(card.id); dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
