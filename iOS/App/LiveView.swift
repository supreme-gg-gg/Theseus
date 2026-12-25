import SwiftUI

/// Live: portrait, cards first. Top to bottom: the time and state with Pause and End in the toolbar, the current
/// topic, the cards (newest on top), earlier topics as a short list, and Ask in a bar at the bottom.
struct LiveView: View {
    @EnvironmentObject var app: PhoneModel
    @ObservedObject var session: Session
    @State private var openCard: Card?
    @State private var openTopic: MapNode?
    @State private var typing = false
    @State private var showAllTopics = false
    private static let topicsShown = 3
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in ScrollView {
                VStack(alignment: .leading, spacing: Space.large) {
                    if let banner { BannerView(text: banner.text, symbol: banner.symbol) }
                    CurrentTopicPanel(map: session.map, lines: session.lines.count, flagged: flagged) { openTopic = $0 }
                    cardsSection(scroll)
                    topicsSection
                }
                .padding(Space.large)
                .environment(\.sessionLanguage, session.language)   // the topic, cards and topic list; the bars stay in English
            } }
            .background(Color(.systemGroupedBackground))
            .scrollEdgeEffectStyle(.hard, for: .bottom)   // cards scroll under Ask without showing through its words
            .safeAreaBar(edge: .bottom) { AskBar(session: session, typing: $typing) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .sheet(item: $openCard) { CardDetailView(card: $0) { session.dismiss($0) }.environment(\.sessionLanguage, session.language) }
        .sheet(item: $openTopic) {
            TopicOutlineView(map: session.map, topic: $0, flagged: flagged).environment(\.sessionLanguage, session.language)
        }
        .sheet(isPresented: $typing) { TypeQuestionView(session: session) }
        .overlay {
            if app.ending {
                ProgressView("Writing the recap…")
                    .padding(Space.large * 1.5)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if app.canResume {
                Button { app.resumeListening() } label: { Label("Resume", systemImage: "play.fill") }
            } else {
                Button { app.pause() } label: { Label("Pause", systemImage: "pause.fill") }
                    .disabled(app.ending || !app.isListening)
            }
        }
        ToolbarItem(placement: .principal) { LiveStatus(session: session) }
        ToolbarItem(placement: .topBarTrailing) {
            Button("End") { app.end() }.disabled(app.ending)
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

    private var emptyHint: String {
        switch session.meta.proactivity {
        case .off: return "Cards are off. Hold the button below to ask a question."
        case .quiet: return "Claims worth checking are listed here. Tap Check to look one up."
        case .balanced, .eager: return "Cards appear here when something said is worth checking."
        }
    }

    /// Points with a reasoning note.
    private var flagged: Set<String> { Set(session.notes.byNode(session.map).keys) }

    @ViewBuilder private func cardsSection(_ scroll: ScrollViewProxy) -> some View {
        let cards = visibleCards
        let noCards = cards.isEmpty && session.pendingQuestions.isEmpty && session.checkingClaim == nil
        VStack(alignment: .leading, spacing: Space.medium) {
            // With claims to check and no cards yet, the list has its own heading.
            if !noCards || session.claims.isEmpty {
                HStack {
                    SectionLabel(text: session.language[.cards])
                    Spacer()
                    ClaimCountButton(session: session, scroll: scroll)
                        .font(.subheadline)
                        .padding(.vertical, -Space.medium)   // a finger-sized target without a taller heading
                }
            }
            ForEach(session.pendingQuestions, id: \.self) { q in PendingCard(title: session.language[.answering], text: q) }
            if let claim = session.checkingClaim { PendingCard(title: session.language[.researching], text: claim) }
            if noCards && session.claims.isEmpty {
                VStack(alignment: .leading, spacing: Space.small) {
                    Text(emptyHint)
                    Text("\(app.isListening ? PhoneAudio.inputName.map { "Listening with \($0). " } ?? "" : "")Only text is kept, never audio.")
                        .font(.footnote)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            ForEach(cards) { item in
                Group {
                    switch item {
                    case .card(let card):
                        Button { openCard = card } label: { PhoneCardView(card: card) }
                            .buttonStyle(.pressable)
                            .contextMenu {
                                Button { session.dismiss(card.id) } label: { Label("Hide", systemImage: "eye.slash") }
                            }
                    case .note(let note):
                        ReasoningNoteView(note: note, name: session.shownName) { session.dismissNote(note.id) }
                    }
                }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            ClaimList(session: session)
        }
        .animation(.unlessReduced(reduceMotion, .snappy), value: cards.map(\.id))
    }

    @ViewBuilder private var topicsSection: some View {
        // The current topic is in Now; this lists the others, most recent first, a few at a time.
        let all = session.map.topics
            .filter { $0.firstLine > 0 && $0.id != session.map.activeTopic }
            .sorted { $0.firstLine > $1.firstLine }
        let topics = showAllTopics ? all : Array(all.prefix(Self.topicsShown))
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: Space.medium) {
                SectionLabel(text: session.language[.earlierTopicsHeading])
                VStack(spacing: 0) {
                    ForEach(topics) { t in
                        Button { openTopic = t } label: { TopicRow(map: session.map, topic: t) }
                            .buttonStyle(.pressable)
                        if t.id != topics.last?.id { Divider().padding(.leading, Space.medium) }
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                if all.count > Self.topicsShown {
                    Button { showAllTopics.toggle() } label: {
                        Text(showAllTopics ? session.language[.showFewer] : session.language.text(.showAll, all.count))
                            .font(.footnote.weight(.medium))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .padding(.vertical, -Space.small)
                    }
                        .buttonStyle(.borderless)
                }
            }
        }
    }
}

/// The toolbar's title: how long the chat has run, whether it is listening, and whether a card is on its way.
struct LiveStatus: View {
    @EnvironmentObject var app: PhoneModel
    @ObservedObject var session: Session

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(spacing: 0) {
                Text(elapsed(ctx.date)).font(.headline.monospacedDigit())
                StatusLine(mic: app.micStatus(at: ctx.date), work: WorkStatus(session)).font(.caption)
            }
        }
        .accessibilityElement(children: .combine)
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
    var body: some View {
        Text(text).font(.headline).accessibilityAddTraits(.isHeader)
    }
}

struct BannerView: View {
    var text: String
    var symbol: String
    var body: some View {
        Label { Text(text) } icon: { Image(systemName: symbol).foregroundStyle(.orange) }
            .labelStyle(.symbolAndText)
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.medium)
            .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
    }
}

// MARK: Current topic

/// The topic being discussed now: its summary and its latest few points. Tap for all of them.
struct CurrentTopicPanel: View {
    var map: ArgumentMap
    var lines: Int
    var flagged: Set<String> = []
    var openAll: (MapNode) -> Void
    @Environment(\.sessionLanguage) private var language
    /// Enough to follow the topic without pushing the cards down the screen.
    static let pointsShown = 4

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Text(language[.currentTopic]).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            if let id = map.activeTopic, let t = map.node(id) {
                Text(language.shown(t.label)).font(.title3.weight(.semibold))
                let points = map.points(in: id)
                if !t.summary.isEmpty {
                    Text(t.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(points.isEmpty ? 3 : 1)
                }
                if !points.isEmpty {
                    VStack(alignment: .leading, spacing: Space.small) {
                        ForEach(points.suffix(Self.pointsShown), id: \.id) { PointRow(node: $0, compact: true, flagged: flagged.contains($0.id)) }
                    }
                    .padding(.top, 2)
                    Button { openAll(t) } label: {
                        Text(points.count > Self.pointsShown ? language.text(.showAllPointsCount, points.count) : language[.showAllPoints])
                            .font(.footnote.weight(.medium))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .padding(.vertical, -Space.small)   // a finger-sized target without a taller gap
                    }
                    .buttonStyle(.borderless)
                }
            } else {
                Text(language[lines == 0 ? .waitingForTalk : .findingTopic])
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.large)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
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
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Image(systemName: symbol).foregroundStyle(color).font(.caption).frame(width: 16).accessibilityLabel(kind)
            Text(node.label).font(compact ? .footnote : .subheadline).lineLimit(compact ? 2 : nil)
            if flagged { ReasoningBadge() }
            if let status {
                Spacer(minLength: Space.small)
                StatusLabel(status: status).font(.caption).fixedSize()
            }
        }
    }

    /// Claims carry where the sides stand; an unjudged claim and other kinds carry none.
    private var status: ClaimStatus? { node.type == .claim ? ClaimStatus(node.status) : nil }

    /// What VoiceOver says for the symbol.
    private var kind: String {
        switch node.type {
        case .pro: return language[.forSide]
        case .con: return language[.against]
        case .evidence: return language[.evidence]
        case .question: return language[.question]
        case .gap: return language[.notRaisedYet]
        default: return language[.point]
        }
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
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            Image(systemName: statusSymbol).foregroundStyle(statusColor).font(.subheadline).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(language.shown(topic.label)).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .padding(Space.medium)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var status: ClaimStatus? { ClaimStatus(map.topicStatus(topic.id)) }

    private var statusWord: String {
        if topic.drift == .tangent { return language[.tangent] }
        return status?.title(in: language) ?? language[.discussed]
    }

    private var statusSymbol: String {
        if topic.drift == .tangent { return "arrow.triangle.branch" }
        return status?.symbol ?? "text.bubble"
    }

    private var statusColor: Color {
        if topic.drift == .tangent { return .gray }
        return status?.color ?? .secondary
    }

    private var subtitle: String {
        var parts = [statusWord]
        let gaps = map.subtree(topic.id).filter { map.node($0)?.type == .gap }.count
        if gaps > 0 { parts.append(language.count(gaps, .gap, .gaps)) }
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
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        NavigationStack {
            List {
                if !topic.summary.isEmpty { Section { Text(topic.summary) } }
                Section(language[.points]) {
                    let rows = flatten(topic.id, depth: 0)
                    if rows.isEmpty { Text(language[.noPointsYet]).foregroundStyle(.secondary) }
                    ForEach(rows, id: \.node.id) { row in
                        PointRow(node: row.node, flagged: flagged.contains(row.node.id)).padding(.leading, CGFloat(row.depth) * 16)
                    }
                }
            }
            .navigationTitle(language.shown(topic.label))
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

/// Hold the wide button while you speak; letting go sends what was said as the question. The keyboard button types one.
struct AskBar: View {
    @EnvironmentObject var app: PhoneModel
    @ObservedObject var session: Session
    @Binding var typing: Bool
    @State private var holding = false
    @State private var hold: Task<Void, Never>?
    @State private var letGoAt = Date.distantPast
    /// A tap, or a hold that heard nothing: the button says how to ask for a moment.
    @State private var hint: String?
    @State private var hintTask: Task<Void, Never>?
    @State private var sent = 0

    private var title: String {
        if holding { return "Let Go to Ask" }
        return hint ?? "Hold to Ask"
    }

    var body: some View {
        HStack(spacing: Space.medium) {
            // A quick tap only says how to ask: the question is what's said while the button is held.
            Button { if !holding, Date().timeIntervalSince(letGoAt) > 0.3 { showHint("Hold While You Speak") } } label: {
                Label(title, systemImage: holding ? "waveform" : "mic.fill")
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .buttonStyle(HoldButtonStyle(active: holding, pressed: pressed))
            .accessibilityLabel(holding ? "Listening for your question" : "Ask out loud")
            .accessibilityHint("Double-tap and hold while you speak, then let go to ask")

            Button { typing = true } label: {
                Label("Type a Question", systemImage: "keyboard").labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .frame(width: 52, height: 52)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
        }
        .padding(.horizontal, Space.large)
        .padding(.vertical, Space.small)
        .disabled(app.ending)
        .sensoryFeedback(.impact(weight: .light), trigger: holding)
        .sensoryFeedback(.success, trigger: sent)
    }

    private func pressed(_ down: Bool) {
        hold?.cancel()
        if down {
            hold = Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.25))
                guard !Task.isCancelled else { return }
                hintTask?.cancel()
                hint = nil
                holding = true
                app.beginAsk()
            }
        } else if holding {
            holding = false
            letGoAt = Date()
            Task {
                if await app.endAsk() { sent += 1 } else if !session.askHeld { showHint("Nothing Heard. Hold While You Speak") }
            }
        }
    }

    private func showHint(_ text: String) {
        hintTask?.cancel()
        hint = text
        hintTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            hint = nil
        }
    }
}

/// A full-width glass capsule that reports press and release.
private struct HoldButtonStyle: ButtonStyle {
    let active: Bool
    let pressed: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(active ? Color.white : .primary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(Capsule())
            .glassEffect(active ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule)
            .onChange(of: configuration.isPressed) { _, down in pressed(down) }
    }
}

/// Content that is itself a button (a card, a row): dims while pressed.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { .init() }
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
