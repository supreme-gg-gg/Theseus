import SwiftUI

/// The connections of the recap on screen, and what was removed while it is open.
@MainActor
final class RecapLinks: ObservableObject {
    @Published private(set) var connections: RecapConnections?
    /// What was just removed keeps its place, with Undo.
    @Published private(set) var shown: [RecapConnections.Item] = []
    /// The themes that each removed one held together.
    @Published private(set) var removed: [String: [Theme]] = [:]

    /// For a recording (ProjectTour.swift), which can't press the buttons.
    static weak var onScreen: RecapLinks?

    func load(_ session: String?, _ project: Project?, library: [SessionSummary]) {
        if TestLaunch.isOn { Self.onScreen = self }
        let current = project.flatMap { Project.find($0.id) }
        connections = session.flatMap { RecapConnections(session: $0, in: current, index: current?.sync(with: library)) }
        let now = connections?.items ?? []
        shown = shown.compactMap { s in now.first { $0.id == s.id } ?? (removed[s.id] != nil ? s : nil) }
        if now.contains(where: { i in !shown.contains { $0.id == i.id } }) { shown = now + shown.filter { removed[$0.id] != nil } }
    }

    func remove(_ i: RecapConnections.Item, with app: AppModel) { change(app) { [self] c in removed[i.id] = c.remove(i.links.map(\.id)) } }
    func undo(_ i: RecapConnections.Item, with app: AppModel) { change(app) { [self] c in c.restore(i.links, themes: removed.removeValue(forKey: i.id) ?? []) } }
    func confirm(_ i: RecapConnections.Item, with app: AppModel) { change(app) { $0.confirm(i.id) } }

    private func change(_ app: AppModel, _ change: (inout ProjectConnections) -> Void) {
        guard let c = connections else { return }
        app.connect(in: c.project, change)
        load(c.session, c.project, library: app.library)
    }
}

/// What the session came back to from the project's earlier ones: each connection with the words of both sides, to
/// remove, and a change of mind to confirm.
struct RecapConnectionsBox: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var links: RecapLinks
    @ObservedObject var filer: ProjectFiler
    @Environment(\.sessionLanguage) private var language
    @Environment(\.dismiss) private var dismiss
    /// More than a few would push the recap itself off the screen.
    @State private var all = false
    private static let few = 5

    var body: some View {
        if let c = links.connections, !links.shown.isEmpty || c.waiting { box(c) }
    }

    private func box(_ c: RecapConnections) -> some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            VStack(alignment: .leading, spacing: 2) {
                Text(language[c.project.podcast ? .connectionsEpisodes : .connectionsConversations]).font(.title3.weight(.semibold))
                if c.waiting {
                    Text(language[filer.working[c.project.id] != nil ? .lookingForConnections : .notComparedYet]).font(.callout).foregroundStyle(.secondary)
                } else if c.themes > 0 {
                    Text(language.text(c.themes == 1 ? .inOneTheme : .inThemes, c.themes, c.project.name)).font(.callout).foregroundStyle(.secondary)
                }
            }
            ForEach(all ? links.shown : Array(links.shown.prefix(Self.few))) { i in
                Divider()
                if links.removed[i.id] != nil { gone(i) } else { row(i, in: c.project) }
            }
            if links.shown.count > Self.few {
                Divider()
                Button(all ? language[.showFewer] : language.text(.showAll, links.shown.count)) { all.toggle() }.buttonStyle(.link)
            }
        }
        .padding(Space.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quinary, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
    }

    private func row(_ i: RecapConnections.Item, in project: Project) -> some View {
        HStack(alignment: .top, spacing: Space.medium) {
            VStack(alignment: .leading, spacing: Space.small) {
                VStack(alignment: .leading, spacing: 2) {
                    // That both are about the subject below is what the box says already.
                    if i.link.kind != .alsoDiscussed { Text(i.link.title(in: language)).font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                    Text(i.subject).font(.headline).fixedSize(horizontal: false, vertical: true)
                }
                let here = language[project.podcast ? .thisEpisode : .thisConversation]
                if i.quoted {
                    side(i.earlier[0])
                    side(i.later[0], name: here)
                } else {
                    WrappingRow(spacing: Space.small) {
                        ForEach(i.earlier) { button($0) }
                        ForEach(i.later) { button($0, name: here) }
                    }
                }
            }
            Spacer(minLength: 0)
            if i.asks {
                Button("Confirm") { links.confirm(i, with: app) }
                    .help("Shows it in the project’s themes too. Until then it isn’t used anywhere.")
            }
            Button("Remove") { links.remove(i, with: app) }
                .help("Takes this connection out of the project")
        }
    }

    private func button(_ m: Moment, name: String? = nil) -> some View {
        MomentButton(moment: m, name: name, opening: { dismiss() }).fixedSize()
    }

    private func side(_ m: Moment, name: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            button(m, name: name)
            Text("\(m.speaker.map { $0 + language[.colon] } ?? "")\(language.quoted(m.quote))")
                .font(.callout)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func gone(_ i: RecapConnections.Item) -> some View {
        HStack(spacing: Space.medium) {
            Text("Removed: \(i.subject)").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            Button("Undo") { links.undo(i, with: app) }
        }
    }
}
