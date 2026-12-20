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
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    switch tab {
                    case .recap: RecapView(recap: recap(session), cost: session.estimatedCost)
                    case .map: ReadOnlyMapView(session: session)
                    case .cards: CardsListView(session: session)
                    case .transcript: TranscriptView(session: session)
                    }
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
                    if let session { ShareLink(item: recap(session).markdown, subject: Text(title)) { Label("Share recap", systemImage: "square.and.arrow.up") } }
                    Button { newTitle = title; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .alert("Rename chat", isPresented: $renaming) {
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

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(recap.title).font(.title2.weight(.bold))
                    Text("\(recap.date.formatted(date: .abbreviated, time: .shortened)) · \(recap.stats)\(cost.map { $0 > 0 ? String(format: " · about $%.2f", $0) : "" } ?? "")")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if !recap.centralQuestion.isEmpty && recap.centralQuestion != recap.title && recap.centralQuestion != "Discussion" {
                        Text(recap.centralQuestion).font(.body).padding(.top, 4)
                    }
                }
                .padding(.vertical, 4)
            }
            if recap.topics.isEmpty {
                Section { Text("No topics were mapped in this chat.").foregroundStyle(.secondary) }
            }
            ForEach(recap.topics) { t in
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(t.label).font(.headline)
                            if t.drift != .onTrack {
                                Text(t.drift == .tangent ? "Tangent" : "Off track")
                                    .font(.caption).padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(Color.orange.opacity(0.18)))
                            }
                        }
                        if !t.summary.isEmpty { Text(t.summary).font(.subheadline) }
                        ForEach(t.agreed, id: \.self) { RecapPoint(status: .agreed, text: $0) }
                        ForEach(t.contested, id: \.self) { RecapPoint(status: .contested, text: $0) }
                        ForEach(t.open, id: \.self) { RecapPoint(status: .unresolved, text: $0) }
                        ForEach(t.gaps, id: \.self) { RecapPoint(status: .notExplored, text: "Not explored: \($0)") }
                    }
                    .padding(.vertical, 4)
                }
            }
            if !recap.notDiscussed.isEmpty {
                Section("Planned but not discussed") {
                    ForEach(recap.notDiscussed, id: \.self) { Text($0).font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            if let followUp = recap.followUp {
                Section { Text(followUp).font(.footnote).foregroundStyle(.secondary) }
            }
            if !recap.checked.isEmpty {
                Section("Checked during the talk") {
                    ForEach(recap.checked) { c in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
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
                Section(Recap.notesTitle) {
                    ForEach(recap.notes) { n in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: ReasoningNote.symbol).foregroundStyle(Color.reasoning)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(n.headline).font(.subheadline.weight(.medium))
                                Text("“\(n.quote)”").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }
}

struct RecapPoint: View {
    var status: ClaimStatus
    var text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: status.symbol).foregroundStyle(status.color).font(.caption)
            Text(text).font(.footnote)
        }
    }
}

/// The whole map after the chat, read-only: drag to pan, pinch to zoom, tap a node for its summary.
struct ReadOnlyMapView: View {
    @ObservedObject var session: Session
    private var map: ArgumentMap { session.map }
    @State private var selected: String?
    @State private var zoom: CGFloat = 0.8
    @State private var expanded: Set<String> = []
    @State private var collapsedByUser: Set<String> = []

    var body: some View {
        let notes = session.notes.byNode(map)
        if map.nodes.isEmpty {
            ContentUnavailableView("No map", systemImage: "point.3.connected.trianglepath.dotted",
                                   description: Text("This chat was too short to map."))
        } else {
            ZStack(alignment: .bottom) {
                MapCanvas(map: map, collapsed: collapsed, flagged: Set(notes.keys), selected: $selected, zoom: $zoom, fitRequest: 0,
                          toggle: { id, wasCollapsed in
                              if wasCollapsed { collapsedByUser.remove(id); expanded.insert(id) }
                              else { expanded.remove(id); collapsedByUser.insert(id) }
                          }, follow: false)
                if let id = selected, let n = map.node(id) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(n.label).font(.headline)
                        if !n.summary.isEmpty { Text(n.summary).font(.subheadline) }
                        ForEach(notes[id] ?? []) { note in
                            ReasoningNoteView(note: note, name: session.displayName) { session.dismissNote(note.id) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding(12)
                    .onTapGesture { selected = nil }
                }
            }
        }
    }

    /// After the chat nothing is "current": every topic starts folded except what the user opened.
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
            LazyVStack(spacing: 10) {
                let items = StackItem.merged(session.cards, session.notes.filter { !$0.dismissed }).reversed()
                if items.isEmpty { Text("No cards in this chat.").foregroundStyle(.secondary).padding(.top, 40) }
                ForEach(Array(items)) { item in
                    switch item {
                    case .card(let c): PhoneCardView(card: c).onTapGesture { open = c }
                    case .note(let note):
                        ReasoningNoteView(note: note, name: session.displayName) { session.dismissNote(note.id) }
                    }
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .sheet(item: $open) { CardDetailView(card: $0) }
    }
}

struct TranscriptView: View {
    @ObservedObject var session: Session
    @State private var renaming: String?
    @State private var name = ""

    var body: some View {
        List(session.lines) { line in
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if let sp = line.speaker {
                        Button(session.displayName(sp)) { renaming = sp; name = session.displayName(sp) }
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
