import SwiftUI

/// One research card: what kind, the headline, a short detail and the verdict. Tap for sources.
/// Same content and wording as the Mac's card (`CardView`), laid out for the phone.
struct PhoneCardView: View {
    var card: Card

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: card.kind.symbol).font(.caption)
                Text(card.originLabel).font(.caption.weight(.semibold))
                Spacer()
                VerdictChip(verdict: card.verdict)
            }
            .foregroundStyle(.secondary)
            if let q = card.question {
                Text("“\(q)”").font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Text(card.headline).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            if !card.detail.isEmpty {
                Text(card.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
            }
            if card.confidence == .low { UnverifiedLabel() }
            if let s = card.sources.first {
                Label(card.sources.count > 1 ? "\(s.title) +\(card.sources.count - 1)" : s.title, systemImage: "link")
                    .font(.caption)
                    .foregroundStyle(.tint)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(card.verdict.color).frame(width: 3).padding(.vertical, 12)
        }
        .contentShape(Rectangle())
    }
}

struct VerdictChip: View {
    var verdict: Verdict
    var body: some View {
        if verdict != .na {
            Text(verdict.label)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(verdict.color.opacity(0.15), in: Capsule())
                .foregroundStyle(verdict.color)
        }
    }
}

/// The Mac's low-confidence warning.
struct UnverifiedLabel: View {
    var body: some View {
        Label(Card.unverifiedNote, systemImage: "exclamationmark.triangle.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.orange)
    }
}

extension Verdict {
    var color: Color {
        switch self {
        case .supported: return .green
        case .disputed: return .red
        case .mixed: return .orange
        case .unclear, .na: return .gray
        }
    }
}

struct CardDetailView: View {
    var card: Card
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text(card.originLabel).font(.caption.weight(.semibold)).foregroundStyle(.secondary); Spacer(); VerdictChip(verdict: card.verdict) }
                        if let q = card.question {
                            Text("“\(q)”").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Text(card.headline).font(.title3.weight(.semibold))
                        Text(card.detail).font(.body)
                        if card.confidence == .low { UnverifiedLabel() }
                        if !card.about.isEmpty {
                            Text("About: \(card.about)").font(.footnote).foregroundStyle(.secondary)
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
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// A card on its way: what is being checked or answered, before there is anything to show.
struct PendingCardView: View {
    var title: String
    var text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(text).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground).opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.secondary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }
}
