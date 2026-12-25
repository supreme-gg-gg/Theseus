import Foundation

/// A topic of one session's map that other sessions of its project discuss too.
struct AlsoIn: Equatable {
    /// Oldest first.
    var sessions: [ProjectIndex.Entry]
    /// Something said about it in each of them.
    var said: [ThemePage.Said]

    /// By the topic's node on the map as it is now.
    static func all(in map: ArgumentMap, of session: String, project: Project?, library: [SessionSummary], root: URL = Session.root) -> [String: AlsoIn] {
        guard let project, project.remembers(session) else { return [:] }
        var out: [String: AlsoIn] = [:]
        for page in ThemePage.all(project, index: project.sync(with: library), library: root, with: session) {
            let sessions = page.sessions.filter { $0.session != session }
            let said = sessions.compactMap { s in page.said.first { $0.moment.session == s.session } }
            for t in page.theme.topics where t.session == session {
                guard let node = map.nodeEver(t.topic)?.id, map.node(node) != nil else { continue }
                var a = out[node] ?? AlsoIn(sessions: [], said: [])
                a.sessions = (a.sessions + sessions.filter { !a.sessions.contains($0) }).sorted { $0.date < $1.date }
                a.said = (a.said + said.filter { s in !a.said.contains { $0.id == s.id } }).sorted { $0.moment.date < $1.moment.date }
                out[node] = a
            }
        }
        return out
    }
}
