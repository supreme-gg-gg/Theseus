import AppKit
import SwiftUI

// MARK: - A project's page

/// A project in the main area: its themes, its sessions, and questions about them.
struct ProjectPage: View {
    @EnvironmentObject var app: AppModel
    let project: Project
    @ObservedObject var answers: ProjectAnswers
    @ObservedObject var filer: ProjectFiler
    @AppStorage(PodcastMode.key) private var podcastMode = false
    @State private var index = ProjectIndex()
    @State private var pages: [ThemePage] = []
    /// The themes were read. Before that the page would open on the wrong part, and forget how far down the right one was.
    @State private var loaded = false
    /// Read only when its tab is opened: it takes every session's file.
    @State private var evidence: ProjectEvidence?
    /// Sessions that aren't connected to the others yet.
    @State private var waiting = 0
    @State private var question = ""
    @State private var removing: Card?
    @FocusState private var asking: Bool

    private var sessions: [SessionSummary] { app.sessions(in: project) }
    private var answered: Int { answers.answers.count + answers.pending.count }
    private var place: Binding<ProjectPlace> {
        Binding(get: { app.projectPlaces[project.id] ?? ProjectPlace() }, set: { app.projectPlaces[project.id] = $0 })
    }
    private var tab: ProjectPlace.Tab { place.wrappedValue.tab ?? (pages.isEmpty ? .sessions : .themes) }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(Space.large)
            Divider()
            if loaded { part } else { Spacer(minLength: 0) }
        }
        .onChange(of: tab, initial: true) { readEvidence() }
        .navigationTitle(project.name)
        .toolbar { toolbar }
        // Read again whenever a session is added, renamed or finished, and when connections were found.
        .onChange(of: app.library, initial: true) { reload() }
        .onChange(of: filer.saves) { reload() }
        .onChange(of: project) { reload() }
        .task { filer.file(project.id) }   // what couldn't be connected before
        .onChange(of: app.focusAskRequest) {
            if !pages.isEmpty { place.wrappedValue.tab = .themes }
            asking = true
        }
        .confirmationDialog("Remove this answer?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) { if let r = removing { answers.remove(r.id) }; removing = nil }
        } message: { Text("You can ask the question again. That is a new call to Claude.") }
    }

    @ViewBuilder private var part: some View {
        switch tab {
        case .themes:
            ProjectThemes(project: project, pages: pages, answers: answered, waiting: writing, place: place, scroll: app.scroll(of: project)) { askField } answerList: { answerList }
        case .sessions:
            KeptScroll(tab, in: app.scroll(of: project)) { sessionList.padding(Space.large) }
            if pages.isEmpty, !sessions.isEmpty {   // the way to ask while there are no themes to go to
                Divider()
                askField.padding(Space.medium).frame(maxWidth: 760)
            }
        case .evidence:
            Group {   // no scroll view until there is something to scroll back down to
                if let evidence {
                    KeptScroll(tab, in: app.scroll(of: project)) { EvidenceList(evidence: evidence, project: project, opened: place.opened).padding(Space.large) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func reload() {
        index = project.sync(with: app.library)
        waiting = project.waiting(index, ProjectConnections(project: project)).count
        pages = ThemePage.all(project, index: index)
        loaded = true
        evidence = nil
        readEvidence()
    }

    private func readEvidence() {
        if tab == .evidence, evidence == nil { evidence = ProjectEvidence(project, pages: pages, index: index) }
    }

    private var header: some View {
        HStack(spacing: Space.medium) {
            VStack(alignment: .leading, spacing: 2) {
                Text(project.name).font(.title2.weight(.semibold)).lineLimit(1)
                Text(facts).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    .help(filer.problem[project.id].map { "Theseus will try again the next time you open this page. \($0)" } ?? "")
            }
            Spacer(minLength: Space.medium)
            Button { app.pickRecordings(to: project) } label: { Label("Import Recordings…", systemImage: "waveform.badge.plus") }
                .labelStyle(.titleAndIcon)
                .help("Choose audio files. Their sessions go in this project. You can also drop files here.")
            Button { app.projectSheet = .addSessions(project) } label: { Label("Add Sessions…", systemImage: "plus") }
                .labelStyle(.titleAndIcon)
                .help("Put sessions you already have in this project")
            Picker("Show", selection: Binding(get: { tab }, set: { place.wrappedValue.tab = $0 })) {
                Text("Themes").tag(ProjectPlace.Tab.themes)
                Text("Sessions").tag(ProjectPlace.Tab.sessions)
                Text("Evidence").tag(ProjectPlace.Tab.evidence)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Menu {
                ProjectCommands(project: project)
            } label: { Label("More", systemImage: "ellipsis").labelStyle(.iconOnly) }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Edit or delete this project")
        }
    }

    /// "9 sessions · Ben, Ana · last on Dec 12", and what is still to be connected.
    private var facts: String {
        var out = [Project.count(sessions.count)]
        let people = index.people
        if !people.isEmpty { out.append(people.prefix(4).joined(separator: ", ") + (people.count > 4 ? " and \(people.count - 4) more" : "")) }
        if let last = sessions.first?.createdAt { out.append("last on \(Moment.day(last))") }
        if let title = filer.working[project.id] { out.append("looking for themes in \(title)") }
        else if waiting > 0, sessions.count > 1 { out.append("\(waiting) not looked through for themes yet") }
        return out.joined(separator: " · ")
    }

    /// In place of where a theme stands, until that is written.
    private var writing: String {
        if filer.problem[project.id] != nil { return "Where this stands isn’t written yet: Theseus couldn’t reach Claude." }
        return app.isListening ? "Where this stands is written when you stop listening." : "Writing where this stands…"
    }

    // MARK: Answers

    private var answerList: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            Text("Your Questions").font(.title2.weight(.semibold))
            ForEach(answers.pending, id: \.self) { PendingCard(title: "Looking through earlier sessions", text: $0) }
            ForEach(answers.answers.reversed()) { c in
                CardView(card: c, session: nil, inline: true, remove: { removing = c })
                    .environment(\.sessionLanguage, SessionLanguage.of(c.question ?? ""))   // an answer is in its question's language
            }
        }
    }

    private var askField: some View {
        TextField("Ask About This Project", text: $question)
            .textFieldStyle(.roundedBorder)
            .controlSize(.large)
            .focused($asking)
            .disabled(sessions.isEmpty)
            .help("Answers come only from what was said in this project’s sessions (⌘K)")
            .onSubmit {
                let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty, !answers.pending.contains(q) else { return }
                question = ""
                place.wrappedValue = ProjectPlace(tab: .themes, shown: .answers)
                Task { await answers.ask(q, library: app.library) }
            }
    }

    // MARK: Sessions

    @ViewBuilder private var sessionList: some View {
        if sessions.isEmpty {
            Text("Nothing here yet. Press \(podcastMode ? "Record" : "Listen") to start a session, import recordings, or add sessions you already have.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(sessions, id: \.path) { s in
                    VStack(spacing: 0) {
                        if s.path != sessions.first?.path { Divider().padding(.horizontal, Space.medium) }
                        ProjectSessionRow(summary: s, project: project, themes: pages.filter { $0.theme.sessions.contains(s.id) }.map(\.theme.name),
                                          topics: index.entries.first { $0.session == s.id }?.topics ?? [])
                    }
                }
            }
            .scrollTargetLayout()
            .padding(.leading, -Space.medium)   // the text lines up with the heading; the highlight reaches past it
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            if app.isListening {
                // The page can be looked at while listening goes on; this is the way back.
                Button { app.openProject = nil } label: { Label("Show Session", systemImage: "waveform") }
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.glassProminent)
                    .help("Back to the session that is listening")
            } else {
                Button { app.toggleListening() } label: { Label(podcastMode ? "Record" : "Listen", systemImage: podcastMode ? "record.circle" : "mic.fill") }
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.glassProminent)
                    .help("Start a new session in this project (⌘L)")
            }
        }
    }
}

private struct ProjectSessionRow: View {
    @EnvironmentObject var app: AppModel
    let summary: SessionSummary
    let project: Project
    let themes: [String]
    let topics: [ProjectIndex.Topic]
    @State private var hovering = false

    /// Its themes, or what it was about while it has none.
    private var line: String { (themes.isEmpty ? summary.topics : themes).joined(separator: " · ") }
    private var forgotten: String? {
        if !project.remembers(summary.id) { return "Not remembered" }
        let n = topics.filter { !project.remembers(summary.id, topic: $0.id) }.count
        return n == 0 ? nil : n == 1 ? "1 topic not remembered" : "\(n) topics not remembered"
    }

    var body: some View {
        HStack(spacing: Space.small) {
            Button { app.open(summary, from: project.id) } label: {
                HStack(spacing: Space.medium) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(summary.displayTitle).font(.body.weight(.medium)).lineLimit(2)
                        if !line.isEmpty { Text(line).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                        if let forgotten { Label(forgotten, systemImage: "eye.slash").font(.caption).foregroundStyle(.secondary) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: Space.medium)
                    Text("\(Moment.day(summary.createdAt)) · \(size)").font(.callout).foregroundStyle(.secondary).fixedSize()
                }
                .padding(Space.medium)
                .contentShape(Rectangle())
                .background(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .help(summary.topics.isEmpty ? "Open this session" : summary.topics.joined(separator: "\n"))
            Menu { commands } label: { Label("More", systemImage: "ellipsis").labelStyle(.iconOnly) }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("What the project remembers of this session, and more")
        }
        .contextMenu { commands }
    }

    @ViewBuilder private var commands: some View {
        Button("Open") { app.open(summary, from: project.id) }
        Divider()
        Toggle("Remember This Session",
               isOn: Binding(get: { project.remembers(summary.id) }, set: { app.remember(summary, in: project, $0) }))
        if !topics.isEmpty {
            Menu("Topics to Remember") {
                ForEach(topics, id: \.id) { t in
                    Toggle(t.label, isOn: Binding(get: { project.remembers(summary.id, topic: t.id) }, set: { app.remember(summary, topic: t.id, in: project, $0) }))
                }
            }
            .disabled(!project.remembers(summary.id))
        }
        Divider()
        Button("Remove from Project") { app.put(summary, in: nil) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: summary.path)]) }
    }

    private var size: String {
        let minutes = "\(max(1, Int(summary.minutes.rounded()))) min"
        return summary.cards == 0 ? minutes : "\(minutes) · \(summary.cards) card\(summary.cards == 1 ? "" : "s")"
    }
}

/// What can be done to a project: in the menu on its page and on its row in the sidebar.
struct ProjectCommands: View {
    @EnvironmentObject var app: AppModel
    let project: Project
    var body: some View {
        Button("Add Sessions…") { app.projectSheet = .addSessions(project) }
        Button("Import Recordings…") { app.pickRecordings(to: project) }
        Button("Edit Project…") { app.projectSheet = .edit(project) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([project.dir]) }
        Divider()
        Button("Delete Project…", role: .destructive) { app.deletingProject = project }
    }
}

/// Add to Project, for one session: a menu with the projects, New Project… and a way out.
struct AddToProjectMenu: View {
    @EnvironmentObject var app: AppModel
    let summary: SessionSummary
    var body: some View {
        let current = app.project(of: summary)
        Menu("Add to Project") {
            ForEach(app.projects) { p in
                Toggle(p.name, isOn: Binding(get: { p.id == current?.id }, set: { _ in app.put(summary, in: p) }))
            }
            if !app.projects.isEmpty { Divider() }
            Button("New Project…") { app.projectSheet = .edit(nil, adding: summary) }
        }
        if let current { Button("Remove from “\(current.name)”") { app.put(summary, in: nil) } }
    }
}

// MARK: - Sheets

struct ProjectEditSheet: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    /// nil for a new one.
    let project: Project?
    let adding: SessionSummary?
    @State private var name: String

    init(project: Project?, adding: SessionSummary?) {
        self.project = project
        self.adding = adding
        _name = State(initialValue: project?.name ?? "")
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name, prompt: Text("Book Club"))
            } header: {
                Text(project == nil ? "New Project" : "Edit Project")
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(project == nil ? "Create" : "Save") {
                    if let project { app.update(project, name: trimmed) } else { app.createProject(name: trimmed, adding: adding) }
                    dismiss()
                }
                .disabled(trimmed.isEmpty)
            }
        }
    }
}

/// Sessions that are in no project, to tick.
struct AddSessionsSheet: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    let project: Project
    /// Ticked, by path.
    @State var chosen: Set<String> = []

    private var free: [SessionSummary] { app.library.filter { app.project(of: $0) == nil && !app.imports.isUnfinished($0.path) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.small) {
                Text("Add Sessions to “\(project.name)”").font(.headline).lineLimit(1)
                Text("Sessions that aren’t in a project yet.").font(.callout).foregroundStyle(.secondary)
            }
            .padding(Space.large)
            Divider()
            List(free, id: \.path) { s in
                Toggle(isOn: Binding(get: { chosen.contains(s.path) }, set: { if $0 { chosen.insert(s.path) } else { chosen.remove(s.path) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.displayTitle).lineLimit(1)
                        Text("\(s.createdAt.formatted(.dateTime.month(.abbreviated).day().year())) · \(max(1, Int(s.minutes.rounded()))) min\(s.topics.isEmpty ? "" : " · " + s.topics.prefix(3).joined(separator: " · "))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .padding(.leading, 4)
                }
                .toggleStyle(.checkbox)
                .padding(.vertical, 3)
            }
            .overlay { if free.isEmpty { Text("Every session is in a project.").foregroundStyle(.secondary) } }
            Divider()
            HStack(spacing: Space.medium) {
                Text("Theseus looks for themes they share with the other sessions. That costs a few cents each.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(chosen.isEmpty ? "Add Sessions" : "Add \(chosen.count) Session\(chosen.count == 1 ? "" : "s")") {
                    app.put(free.filter { chosen.contains($0.path) }, in: project)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
            .padding(Space.large)
        }
        .frame(width: 520, height: 480)
    }
}
