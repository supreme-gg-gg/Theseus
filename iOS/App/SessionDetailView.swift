import SwiftUI

/// A past chat: the recap on top, then the full map, all cards and the transcript. Rename, delete, share.
struct SessionDetailView: View {
    @EnvironmentObject var app: PhoneModel
    let summary: SessionSummary
    @State private var session: Session?
    @State private var tab: Tab = .recap
    @State private var renaming = false
    @State private var newTitle = ""
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    enum Tab: String, CaseIterable, Identifiable { case recap = "Recap", map = "Map", cards = "Cards", transcript = "Transcript"; var id: String { rawValue } }

    var body: some View {
        Group {
            if let session {
                VStack(spacing: 0) {
                    Picker("View", selection: $tab) {
                        ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, Space.large)
                    .padding(.vertical, Space.small)
                    // What the chat produced is in its language; the tabs and the toolbar stay in English.
                    Group {
                        switch tab {
                        case .recap: RecapView(recap: recap(session), cost: session.estimatedCost, dir: session.dir)
                        case .map: ReadOnlyMapView(session: session)
                        case .cards: CardsListView(session: session)
                        case .transcript: TranscriptView(session: session)
                        }
                    }
                    .environment(\.sessionLanguage, session.language)
                }
            } else {
                ContentUnavailableView("Couldn't open this chat", systemImage: "exclamationmark.triangle")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let session {
                        ShareLink(item: SharedSession(dir: session.dir), preview: SharePreview(title)) {
                            Label("Share Session", systemImage: "macbook.and.iphone")
                            Text("AirDrop it to your Mac to continue there")
                        }
                        ShareLink(item: recap(session).markdown, subject: Text(title)) { Label("Share Recap as Text", systemImage: "doc.text") }
                        Divider()
                    }
                    Button { newTitle = title; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                } label: { Label("More", systemImage: "ellipsis") }
            }
        }
        .alert("Rename Chat", isPresented: $renaming) {
            TextField("Title", text: $newTitle)
            Button("Cancel", role: .cancel) {}
            Button("Save") { app.rename(summary, to: newTitle); reload() }
        }
        .confirmationDialog("Delete this chat?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { app.delete(summary); dismiss() }
        } message: { Text("Its recap, cards and transcript are removed from this phone.") }
        .onAppear {
            reload()
            if let t = app.initialTab, let tab = Tab.allCases.first(where: { $0.rawValue.lowercased() == t }) { self.tab = tab }
            app.initialTab = nil
        }
        .onDisappear { session?.close() }
    }

    private var title: String {
        guard let s = session else { return summary.displayTitle }
        return s.summary.displayTitle
    }

    private func reload() {
        session?.close()
        session = Session.open(dir: URL(fileURLWithPath: summary.path), review: true)
    }

    private func recap(_ s: Session) -> Recap { s.recap }
}

/// The one-screen recap: central question, topics in order with where they ended up, open gaps and the cards.
struct RecapView: View {
    let recap: Recap
    /// Estimated spend of the chat, in US$.
    var cost: Double? = nil
    /// The chat's folder, for Continue.
    var dir: URL? = nil
    private var language: SessionLanguage { recap.language }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: Space.small) {
                    Text(recap.title).font(.title2.weight(.bold))
                    Text("\(recap.date.formatted(language.dated(Date.FormatStyle(date: .abbreviated, time: .shortened)))) · \(recap.stats)\(cost.map { $0 > 0 ? " · " + language.text(.aboutCost, $0) : "" } ?? "")")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if !recap.centralQuestion.isEmpty && recap.centralQuestion != recap.title && recap.centralQuestion != "Discussion" {
                        Text(recap.centralQuestion).font(.body).padding(.top, 4)
                    }
                }
                .padding(.vertical, 4)
            }
            if let dir { Section { ContinueRow(dir: dir) } }
            if recap.topics.isEmpty {
                Section { Text(language[.noTopicsMapped]).foregroundStyle(.secondary) }
            }
            ForEach(recap.topics) { t in
                Section {
                    RecapTopic(topic: t, title: .headline)
                    ForEach(t.subtopics) { RecapTopic(topic: $0, title: .subheadline.weight(.semibold)) }
                }
            }
            if !recap.notDiscussed.isEmpty {
                Section(language[.plannedNotDiscussed]) {
                    ForEach(recap.notDiscussed, id: \.self) { Text($0).font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            if let followUp = recap.followUp {
                Section { Text(followUp).font(.footnote).foregroundStyle(.secondary) }
            }
            if !recap.checked.isEmpty {
                Section(language[.checkedDuringTalk]) {
                    ForEach(recap.checked) { c in
                        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                            Image(systemName: c.verdict.symbol ?? "info.circle.fill").foregroundStyle(c.verdict.color)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(c.headline).font(.subheadline.weight(.medium))
                                if !c.about.isEmpty { Text(c.about).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                if let u = c.url, let url = URL(string: u) {
                                    Link(hostName(u), destination: url).font(.caption)
                                }
                            }
                        }
                    }
                }
            }
            if !recap.notes.isEmpty {
                Section(language[.reasoningToRevisit]) {
                    ForEach(recap.notes) { n in
                        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                            Image(systemName: ReasoningNote.symbol).foregroundStyle(Color.reasoning)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(n.headline).font(.subheadline.weight(.medium))
                                Text(language.quoted(n.quote)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

/// Picks a saved chat up where it ended: new lines, cards and topics are added to it.
struct ContinueRow: View {
    @EnvironmentObject var app: PhoneModel
    let dir: URL

    var body: some View {
        if let p = app.setupProgress {
            VStack(alignment: .leading, spacing: Space.small) {
                ProgressView(value: p.fraction)
                Text("Getting ready: downloading \(p.what). This happens once.").font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            Button { app.startListening(continuing: dir) } label: { Label("Continue This Chat", systemImage: "waveform") }
            if let e = app.setupError { ErrorLabel(text: e) }
        }
    }
}

/// One topic of the recap. The topics grouped under it follow as rows of the same section.
struct RecapTopic: View {
    let topic: Recap.Topic
    var title: Font
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            HStack {
                Text(topic.label).font(title)
                DriftLabel(drift: topic.drift)
            }
            if !topic.summary.isEmpty { Text(topic.summary).font(.subheadline) }
            ForEach(topic.agreed, id: \.self) { RecapPoint(status: .agreed, text: $0) }
            ForEach(topic.contested, id: \.self) { RecapPoint(status: .contested, text: $0) }
            ForEach(topic.open, id: \.self) { RecapPoint(status: .unresolved, text: $0) }
            ForEach(topic.gaps, id: \.self) { RecapPoint(status: .notExplored, text: language.text(.notExploredItem, $0)) }
        }
        .padding(.vertical, 4)
    }
}

struct RecapPoint: View {
    var status: ClaimStatus
    var text: String
    @Environment(\.sessionLanguage) private var language
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            Image(systemName: status.symbol).foregroundStyle(status.color).font(.caption).accessibilityLabel(status.title(in: language))
            Text(text).font(.footnote)
        }
    }
}

/// The whole map after the chat, read-only: drag to pan, pinch to zoom, tap a node for its summary.
struct ReadOnlyMapView: View {
    @ObservedObject var session: Session
    private var map: ArgumentMap { session.map }
    @State private var selected: String?
    @State private var openCard: Card?
    @State private var zoom: CGFloat = 1
    @State private var fitRequest = 0
    @State private var expanded: Set<String> = []
    @State private var collapsedByUser: Set<String> = []

    var body: some View {
        let notes = session.notes.byNode(map)
        let cards = session.cards.byNode(map)
        if map.nodes.isEmpty {
            ContentUnavailableView(session.language[.noMap], systemImage: "point.3.connected.trianglepath.dotted",
                                   description: Text(session.language[.tooShortToMap]))
        } else {
            ZStack(alignment: .bottom) {
                MapCanvas(map: map, collapsed: collapsed, flagged: Set(notes.keys), withCards: Set(cards.keys), selected: $selected, zoom: $zoom, fitRequest: fitRequest,
                          toggle: { id, wasCollapsed in
                              if wasCollapsed { collapsedByUser.remove(id); expanded.insert(id) }
                              else { expanded.remove(id); collapsedByUser.insert(id) }
                          }, follow: false, opensOnFirstTopic: true)
                if let id = selected, let n = map.node(id) {
                    VStack(alignment: .leading, spacing: Space.small) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(session.language.shown(n.label)).font(.headline)
                            Spacer(minLength: Space.medium)
                            Button { selected = nil } label: {
                                Label("Close", systemImage: "xmark").labelStyle(.iconOnly)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .padding(-Space.medium)   // a finger-sized target without a taller line
                        }
                        if !n.summary.isEmpty { Text(n.summary).font(.subheadline) }
                        // The newest card: more would cover the map. The rest are in the Cards tab.
                        if let card = cards[id]?.last {
                            Button { openCard = card } label: { PhoneCardView(card: card) }.buttonStyle(.pressable)
                        }
                        ForEach(notes[id] ?? []) { note in
                            ReasoningNoteView(note: note, name: session.shownName) { session.dismissNote(note.id) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.large)
                    .glassEffect(.regular, in: .rect(cornerRadius: Corner.card))
                    .padding(Space.medium)
                } else {
                    Button { fitRequest += 1 } label: {
                        Label("Zoom to Fit", systemImage: "arrow.up.left.and.down.right.magnifyingglass").labelStyle(.iconOnly)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(Space.large)
                }
            }
            .sheet(item: $openCard) { CardDetailView(card: $0).environment(\.sessionLanguage, session.language) }
            .onAppear { if let first = map.topics.min(by: { ($0.firstLine > 0 ? $0.firstLine : .max) < ($1.firstLine > 0 ? $1.firstLine : .max) }) { expanded.insert(first.id) } }
        }
    }

    /// After the chat nothing is "current": every topic starts folded except the first and what the user opened.
    private var collapsed: Set<String> {
        var out = Set<String>()
        for t in map.topics where !map.children(of: t.id).isEmpty { out.insert(t.id) }
        return out.subtracting(expanded).union(collapsedByUser)
    }
}

struct CardsListView: View {
    @ObservedObject var session: Session
    @State private var open: Card?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: Space.medium) {
                let items = StackItem.merged(session.cards, session.notes.filter { !$0.dismissed }).reversed()
                if items.isEmpty { Text(session.language[.noCardsInChat]).foregroundStyle(.secondary).padding(.top, 40) }
                ForEach(Array(items)) { item in
                    switch item {
                    case .card(let c): Button { open = c } label: { PhoneCardView(card: c) }.buttonStyle(.pressable)
                    case .note(let note):
                        ReasoningNoteView(note: note, name: session.shownName) { session.dismissNote(note.id) }
                    }
                }
            }
            .padding(Space.large)
        }
        .background(Color(.systemGroupedBackground))
        .sheet(item: $open) { CardDetailView(card: $0).environment(\.sessionLanguage, session.language) }
    }
}

struct TranscriptView: View {
    @ObservedObject var session: Session
    @State private var renaming: String?
    @State private var name = ""

    var body: some View {
        List(session.lines) { line in
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.small) {
                    if let sp = line.speaker {
                        Button(session.shownName(sp)) { renaming = sp; name = session.shownName(sp) }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.borderless)
                            .foregroundStyle(Color.speaker(sp))
                    }
                    Text("L\(line.n) · \(line.elapsed(since: session.meta.createdAt))").font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
                    if line.ask { Image(systemName: "questionmark.bubble").font(.caption2).foregroundStyle(.tint) }
                }
                Text(line.text).font(.subheadline)
            }
        }
        .listStyle(.plain)
        .alert("Name this speaker", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Save") { if let sp = renaming { session.nameSpeaker(sp, as: name) }; renaming = nil }
        } message: { Text("Used everywhere in this chat, including the recap.") }
    }
}
