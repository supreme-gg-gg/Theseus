import SwiftUI

/// Live: portrait, cards first. Top to bottom: status bar, the current topic, the cards (newest on top),
/// earlier topics as a short list, and the Ask button.
struct LiveView: View {
    @EnvironmentObject var app: PhoneModel
    @ObservedObject var session: Session
    @State private var openCard: Card?
    @State private var openTopic: MapNode?
    @State private var typing = false
    @State private var showAllTopics = false
    private static let topicsShown = 3

    var body: some View {
        VStack(spacing: 0) {
            LiveTopBar(session: session)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let banner { BannerView(text: banner.text, symbol: banner.symbol) }
                    CurrentTopicPanel(map: session.map, lines: session.lines.count, flagged: flagged) { openTopic = $0 }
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
        .sheet(item: $openTopic) { TopicOutlineView(map: session.map, topic: $0, flagged: flagged) }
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

    private var visibleCards: [StackItem] {
        StackItem.merged(session.cards.filter { !$0.dismissed }, session.notes.filter { !$0.dismissed })
    }

    /// Points with a reasoning note.
    private var flagged: Set<String> { Set(session.notes.byNode(session.map).keys) }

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
            ForEach(cards) { item in
                Group {
                    switch item {
                    case .card(let card):
                        PhoneCardView(card: card).onTapGesture { openCard = card }
                            .contextMenu {
                                Button { session.dismiss(card.id) } label: { Label("Hide", systemImage: "eye.slash") }
                            }
                    case .note(let note):
                        ReasoningNoteView(note: note, name: session.displayName) { session.dismissNote(note.id) }
                    }
                }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: cards.map(\.id))
    }

    @ViewBuilder private var topicsSection: some View {
        // The current topic is in Now; this lists the others, most recent first, a few at a time.
        let all = session.map.topics
            .filter { $0.firstLine > 0 && $0.id != session.map.activeTopic }
            .sorted { $0.firstLine > $1.firstLine }
        let topics = showAllTopics ? all : Array(all.prefix(Self.topicsShown))
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Earlier topics", trailing: nil)
                VStack(spacing: 0) {
                    ForEach(topics) { t in
                        Button { openTopic = t } label: { TopicRow(map: session.map, topic: t) }
                            .buttonStyle(.plain)
                        if t.id != topics.last?.id { Divider().padding(.leading, 12) }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                if all.count > Self.topicsShown {
                    Button(showAllTopics ? "Show fewer" : "Show all \(all.count)") { showAllTopics.toggle() }
                        .font(.footnote.weight(.medium))
                        .buttonStyle(.borderless)
                }
            }
        }
    }
}

struct LiveTopBar: View {
    @EnvironmentObject var app: PhoneModel
    @ObservedObject var session: Session

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 10) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(elapsed(ctx.date)).font(.headline.monospacedDigit())
                }
                HStack(spacing: 6) {
                    Circle().fill(app.isListening ? Color.red : Color.secondary)
                        .frame(width: 9, height: 9)
                        .opacity(app.isListening ? 1 : 0.5)
                    Text(app.isListening ? "Listening" : "Paused").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if app.canResume {
                    Button { app.resumeListening() } label: { Label("Resume", systemImage: "play.fill") }
                        .buttonStyle(.bordered)
                } else {
                    Button { app.pause() } label: { Label("Pause", systemImage: "pause.fill") }
                        .buttonStyle(.bordered)
                        .disabled(app.ending || !app.isListening)
                }
                Button("End") { app.end() }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(app.ending)
            }
            .labelStyle(.titleAndIcon)
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var caption: String {
        if app.paused { return "Paused: the mic is off and nothing is checked until you resume." }
        return "Theseus is listening\(PhoneAudio.inputName.map { " with \($0)" } ?? ""). Only text is kept, never audio."
    }

    private func elapsed(_ now: Date) -> String {
        // A continued chat counts on from its talk time, without the break in between.
        let since = session.continued.map { now.timeIntervalSince($0.at) + $0.talkedBefore } ?? now.timeIntervalSince(session.meta.createdAt)
        let s = max(0, Int(since))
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

/// The topic being discussed now: its summary and its latest few points. Tap for all of them.
struct CurrentTopicPanel: View {
    var map: ArgumentMap
    var lines: Int
    var flagged: Set<String> = []
    var openAll: (MapNode) -> Void
    /// Enough to follow the topic without pushing the cards down the screen.
    static let pointsShown = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: "Now", trailing: nil)
            if let id = map.activeTopic, let t = map.node(id) {
                Text(t.label).font(.title3.weight(.semibold))
                if !t.summary.isEmpty {
                    Text(t.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                let points = map.points(in: id)
                if !points.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(points.suffix(Self.pointsShown), id: \.id) { PointRow(node: $0, compact: true, flagged: flagged.contains($0.id)) }
                    }
                    .padding(.top, 2)
                    Button { openAll(t) } label: {
                        HStack(spacing: 4) {
                            Text(points.count > Self.pointsShown ? "All \(points.count) points" : "All points")
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        }
                        .font(.footnote.weight(.medium))
                    }
                    .buttonStyle(.borderless)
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

extension ArgumentMap {
    /// Every point under a topic (claims, for and against, questions, gaps), in the order they came up.
    func points(in topic: String) -> [MapNode] {
        subtree(topic).compactMap { node($0) }
            .filter { $0.id != topic && $0.type != .thread && $0.type != .root }
            .sorted { $0.firstLine < $1.firstLine }
    }
}

/// One point: its kind as a symbol, its text, and a claim's standing as a tag.
struct PointRow: View {
    var node: MapNode
    var compact = false
    /// There is a reasoning note about this point.
    var flagged = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).font(.caption).frame(width: 16)
            Text(node.label).font(compact ? .footnote : .subheadline).lineLimit(compact ? 2 : nil)
            if flagged { ReasoningBadge() }
            if let tag {
                Spacer(minLength: 4)
                Text(tag.text)
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(tag.color.opacity(0.15), in: Capsule())
                    .foregroundStyle(tag.color)
                    .fixedSize()
            }
        }
    }

    /// Claims carry where the sides stand; an unjudged claim and other kinds carry none.
    private var tag: (text: String, color: Color)? {
        guard node.type == .claim, let status = ClaimStatus(node.status) else { return nil }
        return (status.title, status.color)
    }

    private var symbol: String {
        switch node.type {
        case .pro: return "plus.circle"
        case .con: return "minus.circle"
        case .evidence: return "doc.text.magnifyingglass"
        case .question: return "questionmark.circle"
        case .gap: return "circle.dashed"
        case .thread: return "folder"
        default: return "text.bubble"
        }
    }

    /// The map's colour for the node's kind; a plain claim takes the accent so it reads on a white card.
    private var color: Color { node.type == .claim ? .accentColor : node.type.tint }
}

// MARK: Topic list

struct TopicRow: View {
    var map: ArgumentMap
    var topic: MapNode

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

    private var status: ClaimStatus? { ClaimStatus(map.topicStatus(topic.id)) }

    private var statusWord: String {
        if topic.drift == .tangent { return "Tangent" }
        return status?.title ?? "Discussed"
    }

    private var statusColor: Color {
        if topic.drift == .tangent { return .gray }
        return status?.color ?? .secondary
    }

    private var subtitle: String {
        var parts = [statusWord]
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
    var flagged: Set<String> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !topic.summary.isEmpty { Section { Text(topic.summary) } }
                Section("Points") {
                    let rows = flatten(topic.id, depth: 0)
                    if rows.isEmpty { Text("No points yet.").foregroundStyle(.secondary) }
                    ForEach(rows, id: \.node.id) { row in
                        PointRow(node: row.node, flagged: flagged.contains(row.node.id)).padding(.leading, CGFloat(row.depth) * 16)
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
