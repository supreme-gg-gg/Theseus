import SwiftUI

/// Live: portrait, cards first. Top to bottom: status bar, the current topic, the cards (newest on top),
/// every topic as a short list (the current one first, so a one-topic chat can still open its points), and the Ask button.
struct LiveView: View {
    @EnvironmentObject var app: PhoneModel
    @ObservedObject var session: Session
    @State private var openCard: Card?
    @State private var openTopic: MapNode?
    @State private var typing = false

    var body: some View {
        VStack(spacing: 0) {
            LiveTopBar(session: session)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let banner { BannerView(text: banner.text, symbol: banner.symbol) }
                    CurrentTopicPanel(map: session.map, lines: session.lines.count)
                    cardsSection
                    topicsSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            AskBar(session: session, typing: $typing)
        }
        .background(Color(.systemGroupedBackground))
        .sheet(item: $openCard) { CardDetailView(card: $0) }
        .sheet(item: $openTopic) { TopicOutlineView(map: session.map, topic: $0) }
        .sheet(isPresented: $typing) { TypeQuestionView(session: session) }
        .overlay {
            if app.ending {
                ProgressView("Writing the recap…")
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private var banner: (text: String, symbol: String)? {
        if let e = app.micError { return (e, "mic.slash") }
        if app.interrupted { return ("Listening paused for a call or another app. Tap Resume when you're back.", "phone.down") }
        if session.overCostCeiling { return ("Cards are paused: this chat reached its \(session.profile.costCeiling.map { String(format: "$%.2f", $0) } ?? "cost") limit. Ask still works.", "pause.circle") }
        if let e = session.lastError, let at = session.lastErrorAt, Date().timeIntervalSince(at) < 60 {
            return (e, "exclamationmark.triangle")
        }
        return nil
    }

    private var visibleCards: [Card] {
        session.cards.filter { !$0.dismissed }.sorted { $0.createdAt > $1.createdAt }
    }

    @ViewBuilder private var cardsSection: some View {
        let cards = visibleCards
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Cards", trailing: nil)
            ForEach(session.pendingQuestions, id: \.self) { q in PendingCardView(title: "Answering", text: q) }
            if let claim = session.checkingClaim { PendingCardView(title: "Checking", text: claim) }
            if cards.isEmpty && session.pendingQuestions.isEmpty && session.checkingClaim == nil {
                Text(session.meta.proactivity == .off
                     ? "Cards are off. Hold Ask to ask a question."
                     : "Cards appear here when something said is worth checking.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
            ForEach(cards) { card in
                PhoneCardView(card: card).onTapGesture { openCard = card }
                    .contextMenu {
                        Button { session.dismiss(card.id) } label: { Label("Hide", systemImage: "eye.slash") }
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: cards.map(\.id))
    }

    @ViewBuilder private var topicsSection: some View {
        let active = session.map.activeTopic
        let heard = session.map.topics.filter { $0.firstLine > 0 }
        let topics = heard.filter { $0.id == active } + heard.filter { $0.id != active }
        if !topics.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Topics", trailing: nil)
                VStack(spacing: 0) {
                    ForEach(topics) { t in
                        Button { openTopic = t } label: { TopicRow(map: session.map, topic: t, isCurrent: t.id == active) }
                            .buttonStyle(.plain)
                        if t.id != topics.last?.id { Divider().padding(.leading, 12) }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

struct LiveTopBar: View {
    @EnvironmentObject var app: PhoneModel
    @ObservedObject var session: Session

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(elapsed(ctx.date)).font(.headline.monospacedDigit())
                }
                Spacer()
                if app.canResume {
                    Button("Resume") { app.resumeListening() }
                        .buttonStyle(.bordered)
                } else {
                    HStack(spacing: 6) {
                        Circle().fill(app.isListening ? Color.red : Color.secondary)
                            .frame(width: 9, height: 9)
                            .opacity(app.isListening ? 1 : 0.5)
                        Text(app.isListening ? "Listening" : "Paused").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("End") { app.end() }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(app.ending)
            }
            Text("Theseus is listening\(PhoneAudio.inputName.map { " with \($0)" } ?? ""). Only text is kept, never audio.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func elapsed(_ now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(session.meta.createdAt)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct SectionLabel: View {
    var text: String
    var trailing: String?
    var body: some View {
        HStack {
            Text(text.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Spacer()
            if let trailing {
                HStack(spacing: 4) {
                    ProgressView().controlSize(.mini)
                    Text(trailing).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct BannerView: View {
    var text: String
    var symbol: String
    var body: some View {
        Label(text, systemImage: symbol)
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: Current topic

/// The topic being discussed now: its summary, where the sides stand, and its open gap.
struct CurrentTopicPanel: View {
    var map: ArgumentMap
    var lines: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Now", trailing: nil)
            if let id = map.activeTopic, let t = map.node(id) {
                Text(t.label).font(.title3.weight(.semibold))
                if !t.summary.isEmpty { Text(t.summary).font(.subheadline).foregroundStyle(.secondary) }
                let parts = TopicParts(map: map, topic: id)
                if !parts.contested.isEmpty || !parts.agreed.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(parts.contested.prefix(2), id: \.self) { ClaimLine(text: $0, status: "contested") }
                        ForEach(parts.agreed.prefix(1), id: \.self) { ClaimLine(text: $0, status: "agreed") }
                    }
                }
                if let gap = parts.gaps.first {
                    Label(gap, systemImage: "questionmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(lines == 0 ? "Waiting for the conversation…" : "Finding the topic…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !map.centralQuestion.isEmpty && map.centralQuestion != "Discussion" {
                Text(map.centralQuestion).font(.caption).foregroundStyle(.tertiary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct ClaimLine: View {
    var text: String
    var status: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: status == "agreed" ? "checkmark.circle.fill" : "arrow.left.arrow.right.circle")
                .foregroundStyle(status == "agreed" ? Color.green : Color.orange)
                .font(.caption)
            Text(text).font(.footnote)
        }
    }
}

/// Claims and gaps under one topic, by status.
struct TopicParts {
    var agreed: [String] = []
    var contested: [String] = []
    var open: [String] = []
    var gaps: [String] = []

    init(map: ArgumentMap, topic: String) {
        for id in map.subtree(topic) where id != topic {
            guard let n = map.node(id) else { continue }
            switch n.type {
            case .claim:
                switch n.status {
                case "agreed": agreed.append(n.label)
                case "contested": contested.append(n.label)
                case "open": open.append(n.label)
                default: break
                }
            case .question: open.append(n.label)
            case .gap: gaps.append(n.label)
            default: break
            }
        }
    }
}

// MARK: Topic list

struct TopicRow: View {
    var map: ArgumentMap
    var topic: MapNode
    var isCurrent = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(statusColor).frame(width: 8, height: 8).padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(topic.label).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary).padding(.top, 4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var statusWord: String {
        if topic.drift == .tangent { return "Tangent" }
        switch map.topicStatus(topic.id) {
        case "agreed": return "Agreed"
        case "contested": return "Contested"
        case "open": return "Unresolved"
        default: return "Discussed"
        }
    }

    private var statusColor: Color {
        if topic.drift == .tangent { return .gray }
        switch map.topicStatus(topic.id) {
        case "agreed": return .green
        case "contested": return .orange
        case "open": return .blue
        default: return .secondary
        }
    }

    private var subtitle: String {
        var parts = isCurrent ? ["Now", statusWord] : [statusWord]
        let gaps = map.subtree(topic.id).filter { map.node($0)?.type == .gap }.count
        if gaps > 0 { parts.append(gaps == 1 ? "1 gap" : "\(gaps) gaps") }
        if !topic.summary.isEmpty { parts.append(topic.summary) }
        return parts.joined(separator: " · ")
    }
}

/// A topic's claims as an indented outline of for and against points.
struct TopicOutlineView: View {
    var map: ArgumentMap
    var topic: MapNode
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !topic.summary.isEmpty { Section { Text(topic.summary) } }
                Section("Points") {
                    let rows = flatten(topic.id, depth: 0)
                    if rows.isEmpty { Text("No points yet.").foregroundStyle(.secondary) }
                    ForEach(rows, id: \.node.id) { row in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: symbol(row.node.type)).foregroundStyle(color(row.node.type)).font(.caption)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.node.label).font(.subheadline)
                                if let s = row.node.status, row.node.type == .claim {
                                    Text(s.capitalized).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(.leading, CGFloat(row.depth) * 16)
                    }
                }
            }
            .navigationTitle(topic.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func flatten(_ id: String, depth: Int) -> [(node: MapNode, depth: Int)] {
        map.children(of: id).sorted { $0.firstLine < $1.firstLine }.flatMap { c in [(c, depth)] + flatten(c.id, depth: depth + 1) }
    }

    private func symbol(_ t: NodeType) -> String {
        switch t {
        case .pro: return "plus.circle"
        case .con: return "minus.circle"
        case .evidence: return "doc.text.magnifyingglass"
        case .question: return "questionmark.circle"
        case .gap: return "circle.dashed"
        case .thread: return "folder"
        default: return "text.bubble"
        }
    }

    private func color(_ t: NodeType) -> Color {
        switch t {
        case .pro: return .green
        case .con: return .red
        case .gap: return .secondary
        default: return .accentColor
        }
    }
}

// MARK: Ask

/// Hold to ask out loud (the next thing said is the question); tap to type one.
struct AskBar: View {
    @EnvironmentObject var app: PhoneModel
    @ObservedObject var session: Session
    @Binding var typing: Bool
    @GestureState private var holding = false

    var body: some View {
        let armed = session.askArmedUntil != nil
        HStack(spacing: 10) {
            Label(holding ? "Ask now… then let go" : armed ? "Listening for your question…" : "Hold to ask", systemImage: "mic.fill")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background((armed || holding ? Color.accentColor : Color(.tertiarySystemFill)), in: Capsule())
                .foregroundStyle(armed || holding ? Color.white : Color.primary)
                .gesture(
                    LongPressGesture(minimumDuration: 0.25)
                        .sequenced(before: DragGesture(minimumDistance: 0))
                        .updating($holding) { value, state, _ in
                            if case .second(true, _) = value { state = true }
                        }
                        .onChanged { value in
                            if case .second(true, _) = value, session.askArmedUntil == nil { app.armQuestion() }
                        }
                        .onEnded { _ in app.releaseQuestion() }
                )
                .simultaneousGesture(TapGesture().onEnded { typing = true })
                .accessibilityLabel("Ask")
                .accessibilityHint("Hold and speak a question, or tap to type one")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .sensoryFeedback(.impact(weight: .light), trigger: holding)
    }
}

struct TypeQuestionView: View {
    @ObservedObject var session: Session
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Ask Theseus a question", text: $text, axis: .vertical)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
            }
            .navigationTitle("Ask")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Ask", action: send).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.height(220)])
    }

    private func send() {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        session.addUtterance(q, source: .typed, forceAsk: true)
        dismiss()
    }
}
