import Foundation

/// `--show project:<steps>`, for screenshots and recordings with `--record-frames`: opens one thing after another in
/// the library's first project. Steps are separated by commas, each with the seconds it stays, such as
/// `project:theme1*6,moment1.2*5,sessions*4`. When each began is written to `steps.txt` beside the frames.
///
/// - `theme1`: the first theme in the list. `moment1.2`: opens the second thing said under it.
/// - `sessions`, `answers`: the project's sessions; the questions asked.
/// - `evidence`: its checked cards; `evidence2.1` with the first card of the second group open.
/// - `scroll300`: scrolls the part of the page that is shown down by 300 points. `back`: the button back to the project, from a session opened there.
/// - `forget1`, `remember1`: whether the project remembers its newest session.
/// - `add`, `close`: the Add Sessions sheet, with two ticked; closes it.
/// - `session1`: opens its newest session; `topic1`: clicks the first topic there that other sessions discuss too. `answer`: opens the first place that session's newest answer points to.
/// - `new`: a new session in the project, with its outline open. `open1`: adds the first question left open; `save`: saves it.
/// - `claim1`: shows or hides the earlier card of the newest claim that has one.
/// - `recap1`: opens its newest session with the recap; `confirm1`, `remove1`, `undo1`: the buttons of the first connection there.
extension AppModel {
    func showProject(_ steps: String) async {
        guard let frames = TestLaunch.framesDir, let p = projects.first else { return }
        let start = Date()
        var log = ""
        for step in steps.split(separator: ",") {
            let parts = step.split(separator: "*")
            let name = String(parts[0].prefix { !$0.isNumber }), numbers = parts[0].drop { !$0.isNumber }.split(separator: ".").compactMap { Int($0) }
            show(name, (numbers.first ?? 1) - 1, (numbers.dropFirst().first ?? 1) - 1, detailed: numbers.count > 1, in: p)
            log += "\(String(format: "%.2f", Date().timeIntervalSince1970)) \(parts[0])\n"
            try? log.write(to: frames.appendingPathComponent("steps.txt"), atomically: true, encoding: .utf8)
            try? await Task.sleep(for: .seconds(parts.count > 1 ? Double(parts[1]) ?? 5 : 5))
        }
        print("tour took \(Int(Date().timeIntervalSince(start))) s")
    }

    private func show(_ step: String, _ n: Int, _ m: Int, detailed: Bool, in p: Project) {
        let sessions = sessions(in: p)
        func pages() -> [ThemePage] { ThemePage.all(p, index: p.sync(with: library)) }
        func page(_ place: ProjectPlace) { projectPlaces[p.id] = place; openProject = p.id }
        switch step {
        case "theme": if let t = pages().dropFirst(n).first { page(ProjectPlace(tab: .themes, shown: .theme(t.id))) }
        case "moment": if let s = pages().dropFirst(n).first?.said.dropFirst(m).first { open(s.moment) }
        case "sessions": page(ProjectPlace(tab: .sessions))
        case "evidence":
            let c = ProjectEvidence(p, pages: pages(), index: p.sync(with: library)).groups.dropFirst(n).first?.cards.dropFirst(m).first
            page(ProjectPlace(tab: .evidence, opened: detailed ? Set(c.map { [$0.id] } ?? []) : []))
        case "answers": page(ProjectPlace(tab: .themes, shown: .answers))
        case "forget", "remember": if let s = sessions.dropFirst(n).first { remember(s, in: p, step == "remember") }
        case "add": projectSheet = .addSessions(p, ticked: Set(library.filter { project(of: $0) == nil }.prefix(2).map(\.path)))
        case "close": projectSheet = nil
        case "topic": mapTopic.send(n)
        case "session": if let s = sessions.dropFirst(n).first { open(s, from: shownProject?.id) }
        case "back": backToProject()
        case "new":
            newSession()
            put(session.summary, in: p)
            Task { try? await Task.sleep(for: .seconds(0.7)); showOutlineRequest += 1 }   // once its view is there to hear it
        case "open", "save", "claim", "scroll": tourStep.send((step, n))
        case "recap":
            guard let s = sessions.dropFirst(n).first else { return }
            open(s)
            Task { try? await Task.sleep(for: .seconds(0.7)); showRecapRequest += 1 }   // once its view is there to hear it
        case "confirm", "remove", "undo":
            guard let l = RecapLinks.onScreen, let i = l.shown.dropFirst(n).first else { return }
            step == "confirm" ? l.confirm(i, with: self) : step == "remove" ? l.remove(i, with: self) : l.undo(i, with: self)
        case "answer": if let m = session.cards.last(where: { $0.moments?.isEmpty == false })?.moments?.first { open(m) }
        default: print("no such step: \(step)")
        }
    }
}
