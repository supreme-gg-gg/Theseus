import AppKit
import SwiftUI

// MARK: - A project's page

/// A project in the main area: its sessions, and questions about them.
struct ProjectPage: View {
    @EnvironmentObject var app: AppModel
    let project: Project
    @ObservedObject var answers: ProjectAnswers
    @AppStorage(PodcastMode.key) private var podcastMode = false
    @State private var index = ProjectIndex()
    @State private var question = ""
    @State private var showAll = false
    @State private var removing: Card?
    @FocusState private var asking: Bool

    private static let answersShown = 2
    private static let width: CGFloat = 760

    private var sessions: [SessionSummary] { app.sessions(in: project) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.large) {
                    header
                    if !answers.answers.isEmpty || !answers.pending.isEmpty { answerList }
                    sessionList
                }
                .padding(Space.large)
                .frame(maxWidth: Self.width + 2 * Space.large)
                .frame(maxWidth: .infinity)
            }
            Divider()
            askField
        }
        .navigationTitle(project.podcast ? "Podcast" : "Project")   // the name is the page's own heading
        .toolbar { toolbar }
        // Read again whenever a session is added, renamed or finished.
        .onChange(of: app.library, initial: true) { index = project.sync(with: app.library) }
        .onChange(of: app.focusAskRequest) { asking = true }
        .confirmationDialog("Remove this answer?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) { if let r = removing { answers.remove(r.id) }; removing = nil }
        } message: { Text("You can ask the question again. That is a new call to Claude.") }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
            VStack(alignment: .leading, spacing: Space.small) {
                Text(project.name).font(.title2.weight(.semibold)).lineLimit(2)
                Text(facts).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.medium)
            Button { app.pickRecordings(to: project) } label: { Label("Import Recordings…", systemImage: "waveform.badge.plus") }
                .labelStyle(.titleAndIcon)
                .help("Choose audio files. Their sessions go in this project. You can also drop files here.")
            Button { app.projectSheet = .addSessions(project) } label: { Label("Add Sessions…", systemImage: "plus") }
                .labelStyle(.titleAndIcon)
                .help("Put sessions you already have in this project")
            Menu {
                ProjectCommands(project: project)
            } label: { Label("More", systemImage: "ellipsis").labelStyle(.iconOnly) }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Edit or delete this project")
        }
    }

    /// "9 episodes · Ben, Ana · last on Dec 12"
    private var facts: String {
        var out = [project.count(sessions.count)]
        let people = index.people
        if !people.isEmpty { out.append(people.prefix(4).joined(separator: ", ") + (people.count > 4 ? " and \(people.count - 4) more" : "")) }
        if let last = sessions.first?.createdAt { out.append("last on \(last.formatted(.dateTime.month(.abbreviated).day()))") }
        return out.joined(separator: " · ")
    }

    // MARK: Answers

    private var answerList: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack {
                Text("Answers").font(.headline)
                Spacer()
                if answers.answers.count > Self.answersShown {
                    Button(showAll ? "Show Fewer" : "Show All \(answers.answers.count)") { showAll.toggle() }.buttonStyle(.link)
                }
            }
            ForEach(answers.pending, id: \.self) { PendingCard(title: "Looking through earlier \(project.sessionsTitle.lowercased())", text: $0) }
            ForEach(answers.answers.reversed().prefix(showAll ? .max : Self.answersShown)) { c in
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
            .help("Answers come only from what was said in this project’s \(project.sessionsTitle.lowercased()) (⌘K)")
            .onSubmit {
                let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty, !answers.pending.contains(q) else { return }
                question = ""
                Task { await answers.ask(q, library: app.library) }
            }
            .frame(maxWidth: Self.width)
            .padding(.horizontal, Space.large)
            .padding(.vertical, Space.medium)
            .frame(maxWidth: .infinity)
    }

    // MARK: Sessions

    private var sessionList: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            Text(project.sessionsTitle).font(.headline)
            if sessions.isEmpty {
                Text("Nothing here yet. Press \(podcastMode ? "Record" : "Listen") to start \(project.podcast ? "an episode" : "a conversation"), import recordings, or add sessions you already have.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(sessions, id: \.path) { s in
                        if s.path != sessions.first?.path { Divider().padding(.horizontal, Space.medium) }
                        ProjectSessionRow(summary: s) { app.open(s) }
                            .contextMenu {
                                Button("Open") { app.open(s) }
                                Button("Remove from Project") { app.put(s, in: nil) }
                                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: s.path)]) }
                            }
                    }
                }
                .background(.quinary, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            }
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
    let summary: SessionSummary
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: Space.medium) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.displayTitle).font(.body.weight(.medium)).lineLimit(2)
                    if !summary.topics.isEmpty {
                        Text(summary.topics.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: Space.medium)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(summary.createdAt, format: .dateTime.month(.abbreviated).day().year()).font(.callout)
                    Text(size).font(.caption)
                }
                .foregroundStyle(.secondary)
                .fixedSize()
            }
            .padding(Space.medium)
            .contentShape(Rectangle())
            .background(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(summary.topics.isEmpty ? "Open this session" : summary.topics.joined(separator: "\n"))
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
    @State private var podcast: Bool

    init(project: Project?, adding: SessionSummary?) {
        self.project = project
        self.adding = adding
        _name = State(initialValue: project?.name ?? "")
        _podcast = State(initialValue: project?.podcast ?? PodcastMode.isOn)
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name, prompt: Text("Book Club"))
                Toggle("This is a podcast", isOn: $podcast)
            } header: {
                Text(project == nil ? "New Project" : "Edit Project")
            } footer: {
                Text(podcast ? "Its sessions are called episodes." : "Its sessions are called conversations.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(project == nil ? "Create" : "Save") {
                    if let project { app.update(project, name: trimmed, podcast: podcast) } else { app.createProject(name: trimmed, podcast: podcast, adding: adding) }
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
            HStack {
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
