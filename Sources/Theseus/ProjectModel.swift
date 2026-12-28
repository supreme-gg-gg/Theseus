import AppKit
import SwiftUI

/// The sheets and questions about projects. They are shown over the whole window, so the sidebar, the menus and the
/// project page can all ask for them.
enum ProjectSheet: Identifiable {
    /// nil: a new project. `adding`: a session to put in it once it is made.
    case edit(Project?, adding: SessionSummary? = nil)
    /// `ticked`: paths of sessions already chosen.
    case addSessions(Project, ticked: Set<String> = [])

    var id: String {
        switch self {
        case .edit(let p, _): return "edit \(p?.id ?? "")"
        case .addSessions(let p, _): return "add \(p.id)"
        }
    }
}

/// What can be dropped on a project in the sidebar: a session from the list under it, or a file from Finder.
enum ProjectDrop: Transferable, Equatable {
    case file(URL), session(path: String)

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation { (url: URL) in Self.file(url) }   // first: Finder offers a file's name as text too
        ProxyRepresentation { (path: String) in Self.session(path: path) }
    }
}

/// A line to show in the transcript of the session in a folder.
struct TranscriptJump: Equatable {
    var path: String
    var line: Int
    /// Tells a second click on the same place from the first.
    var id = UUID()
}

extension AppModel {
    /// The project whose page is shown, or nil for the open session.
    var shownProject: Project? { projects.first { $0.id == openProject } }

    /// The project the open session was opened from, while that session is on screen.
    var projectToGoBackTo: Project? { shownProject == nil ? project(id: cameFrom) : nil }
    /// Its page opens where it was left (`projectPlaces`, `projectScrolls`).
    func backToProject() { if let p = projectToGoBackTo { openProject = p.id } }

    func scroll(of p: Project) -> ScrollPlace {
        if let s = projectScrolls[p.id] { return s }
        let s = ScrollPlace()
        projectScrolls[p.id] = s
        return s
    }

    /// nil also for a project this Mac doesn't have. For a recording that is being imported: the one it is going to.
    func project(of s: SessionSummary) -> Project? {
        project(id: imports.isUnfinished(s.path) ? imports.item(at: s.path)?.project ?? s.project : s.project)
    }
    func project(id: String?) -> Project? { projects.first { $0.id == id } }
    func sessions(in p: Project) -> [SessionSummary] { library.filter { $0.project == p.id } }

    /// Moves a session to a project, or out of any (nil). It may be the open one.
    func put(_ s: SessionSummary, in p: Project?) { put([s], in: p) }
    func put(_ list: [SessionSummary], in p: Project?) {
        for s in list {
            // Half a session has no place in a project yet: it goes there when it is ready.
            if imports.isUnfinished(s.path) { imports.setProject(s.path, to: p?.id) } else { Project.put(sessionAt: URL(fileURLWithPath: s.path), in: p?.id) }
        }
        objectWillChange.send()   // the open session's summary comes from the session itself
        refreshLibrary()
        filer.file(p?.id)
    }

    /// Whether a session, or one of its topics, is used when the project's sessions are looked up and connected.
    func remember(_ s: SessionSummary, topic: String? = nil, in p: Project, _ on: Bool) {
        guard var p = Project.find(p.id) else { return }
        p.remember(s.id, topic: topic, on)
        p.save()
        refreshLibrary()
        filer.file(p.id)
    }

    /// Changes what was found between two sessions. Where a theme stands is then written again if its moments changed.
    func connect(in p: Project, _ change: (inout ProjectConnections) -> Void) {
        var c = ProjectConnections(project: p)
        change(&c)
        c.save(to: p)
        filer.file(p.id)
    }

    /// Sessions go in the project; recordings go to the import sheet, with the project chosen.
    func drop(_ items: [ProjectDrop], on p: Project) -> Bool {
        let paths = items.compactMap { if case .session(let path) = $0 { path } else { nil } }
        let files = items.compactMap { if case .file(let url) = $0 { url } else { nil } }
        let dropped = library.filter { paths.contains($0.path) }
        put(dropped, in: p)
        return !files.isEmpty && addFiles(files, to: p) || !dropped.isEmpty
    }

    /// The whole card behind an earlier check, from its own session.
    func card(of e: EarlierCheck, in project: String?) -> Card? {
        guard let entry = Project.find(project)?.index.entries.first(where: { $0.session == e.session }) else { return nil }
        return Files.readJSON(Session.root.appendingPathComponent(entry.folder).appendingPathComponent("cards.json"), as: [Card].self)?.first { $0.id == e.card }
    }

    func createProject(name: String, adding s: SessionSummary?) {
        guard let p = Project.create(name: name) else {
            notice = ("Couldn’t make the project", "Theseus can’t write to \(Project.root.path).")
            return
        }
        if let s { put(s, in: p) } else { refreshLibrary() }
        openProject = p.id
    }

    func update(_ p: Project, name: String) {
        var p = p
        p.name = name
        p.save()
        refreshLibrary()
    }

    /// Only the project's own folder: its index and answers. The sessions stay where they are.
    func trash(_ p: Project) {
        if openProject == p.id { openProject = nil }
        try? FileManager.default.trashItem(at: p.dir, resultingItemURL: nil)
        refreshLibrary()
    }

    /// One per project for as long as the app runs, so a question goes on when you leave the page.
    func answers(of p: Project) -> ProjectAnswers {
        if let a = answerStores[p.id] {
            if a.project != p { a.project = p }
            return a
        }
        let a = ProjectAnswers(p)
        answerStores[p.id] = a
        return a
    }

    /// Everyone named in the project's sessions, to offer when naming a speaker in another one.
    func people(in project: String?) -> [String] { self.project(id: project)?.index.people ?? [] }

    // MARK: Moments

    /// The session a moment is in, if it is still in the library.
    func summary(of m: Moment) -> SessionSummary? {
        session.meta.id == m.session ? session.summary : library.first { $0.id == m.session }
    }

    /// Opens the session of a moment, with its transcript at that line. Going on from one moment to the next keeps the
    /// way back to the project.
    func open(_ m: Moment) {
        guard let s = summary(of: m) else { return }
        open(s, recap: false, from: shownProject?.id ?? cameFrom)
        // A test launch shares the person's settings and must not change them; it can pass `-showTranscript YES`.
        if !TestLaunch.isOn { UserDefaults.standard.set(true, forKey: "showTranscript") }
        jump = TranscriptJump(path: s.path, line: m.line)
    }
}

/// The places in earlier sessions a card rests on.
struct MomentButtons: View {
    let moments: [Moment]
    var body: some View {
        WrappingRow(spacing: Space.small) { ForEach(moments) { MomentButton(moment: $0, previewed: $0 == moments.first && TestLaunch.shows("moment-preview")) } }
    }
}

/// "Ep 2 · 14:20": opens that session at that line.
struct MomentButton: View {
    @EnvironmentObject var app: AppModel
    let moment: Moment
    /// For a screenshot of what shows while listening.
    var previewed = false
    /// In place of the session's name, for a moment in the one on screen.
    var name: String? = nil
    /// Before the session opens, such as closing the sheet the button is on.
    var opening: () -> Void = {}
    @State private var preview = false
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        let s = app.summary(of: moment)
        Button {
            // Opening another session stops listening, so that is asked for on its own.
            if app.isListening { preview = true } else { opening(); app.open(moment) }
        } label: {
            Label(name.map { "\($0) · \(Moment.time(moment.seconds))" } ?? moment.label(title: s?.displayTitle, in: language), systemImage: "text.quote").labelStyle(.symbolAndText).lineLimit(1)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .disabled(s == nil)
        .help(s == nil ? "This session is no longer in the library" : "\(moment.speaker.map { "\($0): " } ?? "")\(language.quoted(moment.quote))")
        .popover(isPresented: $preview) {
            MomentPreview(moment: moment, title: s?.displayTitle ?? moment.title) { preview = false; opening(); app.open(moment) }
        }
        .task {
            guard previewed else { return }
            try? await Task.sleep(for: .seconds(2))
            preview = true
        }
    }
}

/// Views side by side at their own size, going on to the next row when one is full.
struct WrappingRow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let places = places(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: places.map(\.maxX).max() ?? 0, height: places.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, r) in zip(subviews, places(subviews, width: bounds.width)) {
            v.place(at: CGPoint(x: bounds.minX + r.minX, y: bounds.minY + r.minY), proposal: ProposedViewSize(r.size))
        }
    }

    private func places(_ subviews: Subviews, width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        return subviews.map { v in
            let size = v.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { (x, y, row) = (0, y + row + spacing, 0) }
            defer { x += size.width + spacing; row = max(row, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

/// While listening: what was said there, without leaving the discussion.
private struct MomentPreview: View {
    let moment: Moment
    let title: String
    let open: () -> Void
    @Environment(\.sessionLanguage) private var language

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Text(title).font(.headline).lineLimit(2)
            Text("\(moment.date.formatted(language.dated(Date.FormatStyle(date: .abbreviated, time: .omitted)))) · \(Moment.time(moment.seconds))").font(.caption).foregroundStyle(.secondary)
            Text("\(moment.speaker.map { "\($0): " } ?? "")\(language.quoted(moment.quote))").font(.callout).fixedSize(horizontal: false, vertical: true)
            Button("Stop Listening and Open", action: open)
                .controlSize(.small)
                .help("Opens that session. This one is finished as if you had pressed End, and you can continue it.")
        }
        .padding(Space.large)
        .frame(width: 320, alignment: .leading)
    }
}
