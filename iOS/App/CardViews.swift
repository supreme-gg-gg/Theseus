import SwiftUI

/// One research card: what kind, the headline, a short detail and the verdict. Tap for sources.
/// Same content and wording as the Mac's card (`CardView`), laid out for the phone.
struct PhoneCardView: View {
    var card: Card

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            CardKicker(card: card)
            if let q = card.question {
                Text("“\(q)”").font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Text(card.headline).font(.headline).fixedSize(horizontal: false, vertical: true)
            if !card.detail.isEmpty {
                Text(card.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
            }
            if card.confidence == .low { UnverifiedLabel() }
            if let about = card.reLine {
                Text(about).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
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

struct CardDetailView: View {
    var card: Card
    /// Hides the card from the live chat; nil after the chat.
    var hide: ((String) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: Space.small) {
                        CardKicker(card: card)
                        if let q = card.question {
                            Text("“\(q)”").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Text(card.headline).font(.title3.weight(.semibold))
                        Text(card.detail).font(.body)
                        if card.confidence == .low { UnverifiedLabel() }
                        if let about = card.reLine {
                            Text(about).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                if !card.sources.isEmpty {
                    Section("Sources") {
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
                    LabeledContent("Confidence", value: card.confidence.rawValue.capitalized)
                    LabeledContent("Time", value: card.createdAt.formatted(date: .omitted, time: .shortened))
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
