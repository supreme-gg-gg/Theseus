import SwiftUI

/// The live argument map: an overview to glance at while talking.
///   root (central question) → topics (threads, maybe sub-topics) → positions (claims) → main reasons for / against
/// What it should answer at a glance: where are we now, what have we covered, what haven't we touched,
/// and have we drifted. So:
///   - the current branch is highlighted and kept in view;
///   - branches away from the current one collapse to a single line with a count (nothing is deleted);
///   - outline topics nobody has discussed yet show as dashed "not discussed yet";
///   - off-track threads are faded, tangents have an orange dashed border.
/// Navigation: drag to pan, pinch or ⌘-scroll to zoom, Fit to see everything, click a node for details.
struct ArgumentMapPanel: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var session: Session
    @State private var selected: String?
    /// The user's own expand/collapse choices; they override the automatic ones.
    @State private var userExpanded: Set<String> = []
    @State private var userCollapsed: Set<String> = []
    @State private var zoom: CGFloat = 1
    @State private var fitRequest = 0
    /// By topic: where else in the project it was discussed.
    @State private var compared: [String: AlsoIn] = [:]
    /// What earlier sessions of the project left open, to know a topic again that was taken from there.
    @State private var leftOpen: [LeftOpen] = []
    private var alsoIn: [String: AlsoIn] {
        AlsoIn.pickedUp(in: session.map, outline: session.meta.outline, questions: leftOpen).merging(compared) { $0.with($1) }
    }

    var body: some View {
        let alsoIn = alsoIn
        VStack(spacing: 0) {
            header
            ZStack(alignment: .bottom) {
                if session.map.nodes.isEmpty {
                    emptyState
                } else {
                    MapCanvas(map: session.map,
                              collapsed: MapFocus.collapsed(session.map, userExpanded: userExpanded, userCollapsed: userCollapsed),
                              flagged: Set(session.notes.byNode(session.map).keys),
                              withCards: Set(session.cards.byNode(session.map).keys),
                              alsoIn: alsoIn.mapValues { Moment.names($0.sessions, in: session.language) },
                              selected: $selected, zoom: $zoom, fitRequest: fitRequest,
                              toggle: toggle)
                }
                if let id = selected, let node = session.map.node(id) {
                    NodeInspector(node: node, session: session, alsoIn: alsoIn[id], close: { selected = nil })
                        .padding(Space.medium)
                }
            }
            .onReceive(app.filer.$saves) { _ in readAlsoIn() }   // now, and whenever sessions were compared
            .onReceive(app.mapTopic) { n in selected = session.map.topics.filter { alsoIn[$0.id] != nil }.dropFirst(n).first?.id }
            .onChange(of: session.meta.project) { readAlsoIn() }
            // Once, also when the session starts listening right away: it is only needed with an outline.
            .task(id: [session.meta.id, session.meta.project ?? "", session.meta.outline.isEmpty ? "" : "outline"]) {
                leftOpen = session.meta.outline.isEmpty ? [] : await LeftOpen.all(in: session.meta.project, before: session.meta.id)
            }
            .onChange(of: app.library) { readAlsoIn() }
            .environment(\.sessionLanguage, session.language)   // the map and a node's panel; the header stays in English
        }
    }

    private func readAlsoIn() {
        // Nothing is compared while listening, so there is nothing to read again then.
        if !app.isListening { compared = AlsoIn.all(in: session.map, of: session.meta.id, project: Project.find(session.meta.project), library: app.library) }
    }

    private func zoom(_ z: AppModel.MapZoom) {
        switch z {
        case .in: zoom = min(2, zoom + 0.15)
        case .out: zoom = max(0.3, zoom - 0.15)
        case .fit: fitRequest += 1
        }
    }

    private func toggle(_ id: String, currentlyCollapsed: Bool) {
        if currentlyCollapsed {
            userCollapsed.remove(id); userExpanded.insert(id)
        } else {
            userExpanded.remove(id); userCollapsed.insert(id)
        }
    }

    private var header: some View {
        PanelHeader {
            Text(session.map.centralQuestion.isEmpty ? "Argument Map" : session.map.centralQuestion)
                .help(session.map.centralQuestion)
        } controls: {
            ControlGroup {
                Button { zoom(.out) } label: { Label("Zoom Out", systemImage: "minus.magnifyingglass") }
                    .help("Zoom out (⌘-)")
                Button { zoom(.fit) } label: { Label("Zoom to Fit", systemImage: "arrow.up.left.and.down.right.magnifyingglass") }
                    .help("Zoom to fit the whole map (⌘0)")
                Button { zoom(.in) } label: { Label("Zoom In", systemImage: "plus.magnifyingglass") }
                    .help("Zoom in (⌘+)")
            }
            .labelStyle(.iconOnly)
            .fixedSize()
            .disabled(session.map.nodes.isEmpty)
        }
        .onReceive(app.mapZoom) { zoom($0) }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(app.importingOpenSession ? "The map is on its way" : "The map builds itself as you talk", systemImage: "point.3.connected.trianglepath.dotted")
        } description: {
            Text(app.importingOpenSession ? "First the topics appear, then the positions taken in each and the main reasons for and against." :
                 "Topics, the positions taken and the main reasons for and against appear here. Add an outline to see which topics are still to come.")
        } actions: {
            // Nothing is open yet, so this is where someone with a recording looks.
            if session.lines.isEmpty, !app.isListening, !app.importingOpenSession {
                VStack(spacing: Space.small) {
                    Button("Import Recordings…") { app.pickRecordings() }
                        .help("Choose one or several audio files (⇧⌘I)")
                    Text("Or drop audio files on the window.").font(.callout).foregroundStyle(.secondary)
                }
                .padding(.top, Space.medium)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct NodeInspector: View {
    let node: MapNode
    @ObservedObject var session: Session
    /// What other sessions of the project said on this topic.
    var alsoIn: AlsoIn? = nil
    let close: () -> Void
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            HStack(alignment: .top) {
                Text(language.shown(node.label)).font(.headline)
                Spacer()
                Button(action: close) { Label("Close", systemImage: "xmark").labelStyle(.iconOnly) }
                    .buttonStyle(.borderless)
                    .help("Close")
            }
            if !node.summary.isEmpty { Text(node.summary).font(.callout) }
            if node.firstLine > 0, node.firstLine <= session.lines.count {
                let line = session.lines[node.firstLine - 1]
                Text(language.text(.firstSaid, line.text))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(3)
            } else if node.type != .root && node.type != .gap {
                Text(language[.notDiscussedYet]).font(.caption).foregroundStyle(.secondary)
            }
            if let alsoIn {
                Label(language.text(.alsoIn, Moment.names(alsoIn.sessions, in: language)), systemImage: "link").labelStyle(.symbolAndText)
                    .font(.caption).foregroundStyle(.secondary)
                // The newest two: more would push the panel over the map. The theme's page has all of them.
                ForEach(alsoIn.said.suffix(2)) { s in
                    HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                        Text("\(s.moment.speaker.map { $0 + language[.colon] } ?? "")\(language.quoted(s.words))")
                            .font(.callout).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        MomentButton(moment: s.moment).fixedSize()
                    }
                }
            }
            let folded = session.map.folded(into: node.id)
            if !folded.isEmpty {
                DisclosureGroup(language.count(folded.count, .pointFoldedIn, .pointsFoldedIn)) {
                    VStack(alignment: .leading, spacing: Space.small) {
                        ForEach(folded) { f in
                            Text("• \(f.label)\(f.firstLine > 0 ? "  (L\(f.firstLine))" : "")")
                                .font(.caption).foregroundStyle(.secondary)
                                .help(f.summary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.caption)
            }
            ForEach(session.notes.byNode(session.map)[node.id] ?? []) { note in
                ReasoningNoteView(note: note, name: session.shownName) { session.dismissNote(note.id) }
            }
            // The newest two: a third would push the panel over the map. The rest are under All Cards.
            let cards = Array((session.cards.byNode(session.map)[node.id] ?? []).suffix(2).reversed())
            ForEach(cards) { CardView(card: $0, session: session, startExpanded: cards.count == 1, inline: true) }
            if cards.isEmpty, node.evidence == .unverified {
                Button {
                    session.ask(language.text(.checkThisClaimQuestion, node.summary.isEmpty ? node.label : node.summary))
                } label: {
                    Label(language[.checkThisClaim], systemImage: "magnifyingglass")
                }
            }
        }
        .padding(Space.large)
        .frame(maxWidth: 460, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: Corner.card))
    }
}
