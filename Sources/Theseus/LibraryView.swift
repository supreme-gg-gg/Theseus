import AppKit
import SwiftUI

// MARK: - Sidebar: past sessions

struct SessionSidebar: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var session: Session
    @State private var query = ""
    @State private var renaming: SessionSummary?
    @State private var newTitle = ""
    @State private var trashing: SessionSummary?

    /// The library with the open session's entry kept live.
    private var items: [SessionSummary] {
        let live = session.summary
        var list = app.library.filter { $0.path != live.path }
        if live.lines > 0 || live.hasAudio || app.library.contains(where: { $0.path == live.path }) { list.append(live) }
        return list.sorted { $0.createdAt > $1.createdAt }.filter { $0.matches(query) }
    }

    var body: some View {
        List(selection: Binding(get: { app.shownProject.map { Self.tag($0) } ?? SessionSummary.canonicalPath(session.dir) }, set: { tag in
            if let p = app.projects.first(where: { Self.tag($0) == tag }) { app.openProject = p.id }
            else if let tag, let s = items.first(where: { $0.path == tag }) { app.open(s) }
        })) {
            projectSection
            SidebarHeading("Sessions").padding(.top, Space.medium)
            ForEach(groups, id: \.0) { group in
                Section(group.0) {
                    ForEach(group.1, id: \.path) { s in
                        SessionRow(summary: s, isOpen: s.path == SessionSummary.canonicalPath(session.dir), project: app.project(of: s)?.name)
                            .tag(s.path)
                            .draggable(s.path)
                            .contextMenu {
                                Button("Rename…") { newTitle = s.displayTitle; renaming = s }
                                let isOpen = s.path == SessionSummary.canonicalPath(session.dir)
                                Button(isOpen && app.needsEndToShare ? "End and Share…" : "Share…") {
                                    if isOpen { app.shareOpenSession() } else { app.share(s) }
                                }
                                .disabled(isOpen && app.ending || s.lines == 0)
                                AddToProjectMenu(summary: s)
                                if s.hasAudio {
                                    Button("Export Episode…") { app.exporting = EpisodeTarget(dir: URL(fileURLWithPath: s.path), title: s.displayTitle) }
                                        .disabled(isOpen && (app.ending || app.isListening))
                                }
                                Button("Show in Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: s.path)])
                                }
                                Divider()
                                Button("Move to Trash…", role: .destructive) { trashing = s }
                            }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $query, placement: .sidebar, prompt: "Search")
        .overlay {
            if items.isEmpty, shownProjects.isEmpty {
                Text(query.isEmpty ? "No past sessions yet" : "No matches")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .toolbar {
            ToolbarItem {
                Button { app.pickRecordings() } label: { Label("Import Recordings", systemImage: "waveform.badge.plus") }
                    .help("Import recordings: choose one or several audio files (⇧⌘I)")
            }
            ToolbarItem {
                Button { app.newSession() } label: { Label("New Session", systemImage: "square.and.pencil") }
                    .help("New session (⇧⌘N)")
            }
        }
        .onAppear { app.refreshLibrary() }
        .alert("Rename Session", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Title", text: $newTitle)
            Button("Rename") { if let r = renaming { app.rename(r, to: newTitle) }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Move “\(trashing?.displayTitle ?? "")” to the Trash?",
                            isPresented: Binding(get: { trashing != nil }, set: { if !$0 { trashing = nil } })) {
            Button("Move to Trash", role: .destructive) { if let t = trashing { app.trash(t) }; trashing = nil }
        } message: {
            Text("Its transcript, cards\(trashing?.hasAudio == true ? ", map and recording" : " and map") go to the Trash. You can restore it from there.")
        }
    }

    // MARK: Projects

    private static func tag(_ p: Project) -> String { "project:" + p.id }

    private var shownProjects: [Project] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? app.projects : app.projects.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    @ViewBuilder private var projectSection: some View {
        if query.isEmpty || !shownProjects.isEmpty {
            SidebarHeading("Projects") {
                Button { app.projectSheet = .edit(nil) } label: { Label("New Project…", systemImage: "plus").labelStyle(.iconOnly) }
                    .buttonStyle(.borderless)
                    .help("New project: sessions that belong together, such as a podcast’s episodes")
            }
            ForEach(shownProjects) { p in
                Label(p.name, systemImage: "folder")
                    .lineLimit(1)
                    .badge(items(in: p))
                    .tag(Self.tag(p))
                    .contextMenu { ProjectCommands(project: p) }
                    .dropDestination(for: ProjectDrop.self) { items, _ in app.drop(items, on: p) }
            }
        }
    }

    private func items(in p: Project) -> Int { app.sessions(in: p).count }

    /// Today / Yesterday / This Week / This Month / month names.
    private var groups: [(String, [SessionSummary])] {
        let cal = Calendar.current
        let now = Date()
        func name(_ d: Date) -> String {
            if cal.isDateInToday(d) { return "Today" }
            if cal.isDateInYesterday(d) { return "Yesterday" }
            if let w = cal.dateInterval(of: .weekOfYear, for: now), w.contains(d) { return "This Week" }
            let f = DateFormatter()
            f.dateFormat = cal.isDate(d, equalTo: now, toGranularity: .year) ? "MMMM" : "MMMM yyyy"
            return f.string(from: d)
        }
        var out: [(String, [SessionSummary])] = []
        for s in items {
            let n = name(s.createdAt)
            if let i = out.firstIndex(where: { $0.0 == n }) { out[i].1.append(s) } else { out.append((n, [s])) }
        }
        return out
    }
}

/// "Projects" and "Sessions": above the date headings, and larger, so the two parts of the sidebar read apart.
private struct SidebarHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing
    init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing()
    }
    var body: some View {
        HStack {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing
        }
        .selectionDisabled()
    }
}

struct SessionRow: View {
    let summary: SessionSummary
    let isOpen: Bool
    /// The name of the project it is in.
    var project: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(summary.displayTitle).font(.body.weight(.medium)).lineLimit(2)
            HStack(spacing: Space.small) {
                Text(summary.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                if summary.minutes >= 1 { Text("· \(Int(summary.minutes.rounded())) min") }
                if summary.cards > 0 { Text("· \(summary.cards) card\(summary.cards == 1 ? "" : "s")") }
                if let n = summary.notes { Text("· \(n) note\(n == 1 ? "" : "s")") }
            }
            .font(.caption).foregroundStyle(.secondary)
            if let project {
                Label(project, systemImage: "folder").labelStyle(.symbolAndText)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if !summary.topics.isEmpty {
                Text(summary.topics.prefix(4).joined(separator: " · "))
                    .font(.caption).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .padding(.vertical, 3)
        .help(summary.topics.isEmpty ? summary.displayTitle : summary.topics.joined(separator: "\n"))
    }
}

// MARK: - Recap: one screen per session

struct RecapView: View {
    let recap: Recap
    /// Estimated spend of the session, in US$.
    var cost: Double? = nil
    /// Its recording, when podcast mode made one.
    var episode: EpisodeTarget? = nil
    /// Share the whole session with the other device, and what the button says.
    var shareTitle = "Share Session…"
    var share: (() -> Void)? = nil
    /// The session and its project, for what it came back to.
    var session: String? = nil
    var project: Project? = nil
    @EnvironmentObject var app: AppModel
    @StateObject private var links = RecapLinks()
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var exporting: EpisodeTarget?
    /// The session's language: the recap's own words are in it; the buttons under it stay in English.
    private var language: SessionLanguage { recap.language }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.small) {
                Text(recap.title).font(.title2.weight(.semibold)).lineLimit(2)
                HStack(spacing: Space.small) {
                    // As a string: `Text(_:format:)` writes the date in the app's language, whatever locale the format has.
                    Text(recap.date.formatted(language.dated(.dateTime.weekday(.wide).month().day().hour().minute())))
                    Text("· \(recap.stats)")
                    if let cost, cost > 0 { Text("· " + language.text(.aboutCost, cost)) }
                }
                .font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.large)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.large) {
                    if !recap.centralQuestion.isEmpty && recap.centralQuestion != recap.title && recap.centralQuestion != "Discussion" {
                        Label(recap.centralQuestion, systemImage: "questionmark.circle")
                            .font(.headline)
                    }
                    RecapConnectionsBox(links: links, filer: app.filer)
                    if recap.topics.isEmpty {
                        Text(language[.nothingMapped]).foregroundStyle(.secondary)
                    }
                    ForEach(recap.topics) { t in topic(t) }
                    if !recap.notDiscussed.isEmpty {
                        VStack(alignment: .leading, spacing: Space.small) {
                            Text(language[.plannedNotDiscussed]).font(.headline)
                            ForEach(recap.notDiscussed, id: \.self) { Text("• \($0)").foregroundStyle(.secondary) }
                        }
                    }
                    if let followUp = recap.followUp { Text(followUp).font(.callout).foregroundStyle(.secondary) }
                    if !recap.checked.isEmpty { checkedList }
                    if !recap.notes.isEmpty { notesList }
                }
                .padding(Space.large)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .environment(\.sessionLanguage, language)
            Divider()
            HStack {
                Button(action: copy) { Label(copied ? "Copied" : "Copy as Markdown", systemImage: copied ? "checkmark" : "doc.on.doc") }
                if let share {
                    Button { share() } label: { Label(shareTitle, systemImage: "square.and.arrow.up") }
                        .help("Send the whole session to your iPhone or another Mac, to continue it there")
                }
                if let episode {
                    Button { exporting = episode } label: { Label("Export Episode…", systemImage: "waveform") }
                        .help("Trim the recording, even out its loudness and save one file to upload")
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(Space.large)
        }
        .frame(minWidth: 640, idealWidth: 720, minHeight: 520, idealHeight: 760)
        .sheet(item: $exporting) { EpisodeExportView(target: $0) }
        .onAppear { links.load(session, project, library: app.library) }
        .onReceive(app.filer.$saves.dropFirst()) { _ in links.load(session, project, library: app.library) }   // they are often found while the recap is open
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(recap.markdown + (links.connections?.markdown(in: language) ?? ""), forType: .string)
        copied = true
        Task { try? await Task.sleep(for: .seconds(2)); copied = false }
    }

    private func topic(_ t: Recap.Topic) -> some View {
        VStack(alignment: .leading, spacing: Space.small) {
            topicText(t, title: .title3)
            ForEach(t.subtopics) { sub in
                Divider().padding(.vertical, Space.small)
                topicText(sub, title: .headline)
            }
        }
        .padding(Space.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
    }

    @ViewBuilder
    private func topicText(_ t: Recap.Topic, title: Font) -> some View {
        HStack(spacing: Space.small) {
            Text(t.label).font(title.weight(.semibold))
            DriftLabel(drift: t.drift)
            Spacer()
            Text(language.text(.fromLine, t.firstLine)).font(.caption).foregroundStyle(.secondary)
                .help("Where this topic started in the transcript")
        }
        if !t.summary.isEmpty { Text(t.summary).foregroundStyle(.secondary) }
        bullets(.agreed, t.agreed)
        bullets(.contested, t.contested)
        bullets(.unresolved, t.open)
        bullets(.notExplored, t.gaps)
    }

    @ViewBuilder
    private func bullets(_ status: ClaimStatus, _ items: [String]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                StatusLabel(status: status).font(.caption.weight(.semibold))
                ForEach(items, id: \.self) { Text($0).font(.callout).padding(.leading, 20) }
            }
        }
    }

    private var notesList: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Text(language[.reasoningToRevisit]).font(.headline)
            ForEach(recap.notes) { n in
                HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                    Image(systemName: ReasoningNote.symbol).foregroundStyle(Color.reasoning)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(n.headline).font(.callout.weight(.medium))
                        Text("L\(n.line): " + language.quoted(n.quote)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        }
    }

    private var checkedList: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Text(language[.checkedDuringTalk]).font(.headline)
            ForEach(recap.checked) { c in
                HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                    Image(systemName: c.verdict.symbol ?? "info.circle.fill").foregroundStyle(c.verdict.color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.headline).font(.callout.weight(.medium))
                        Text(c.about).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    if let u = c.url, let url = URL(string: u) {
                        Link(destination: url) { Label("Open Source", systemImage: "arrow.up.right.square").labelStyle(.iconOnly) }.help(u)
                    }
                }
            }
        }
    }
}
