import Foundation

/// `theseus project …`: the project features from the command line, for tests. Needs --library, so a test never writes
/// into the person's own sessions.
extension CLI {
    @MainActor
    static func project(_ args: [String]) async throws -> Int32 {
        let o = try parse(args, switches: ["podcast"])
        guard let what = o.positional.first else { print(usage); return 2 }
        guard useLibrary(o) else { print("theseus project needs --library DIR."); return 2 }
        loadEnv(o)

        if what == "new" {
            guard o.positional.count == 2, let p = Project.create(name: o.positional[1], podcast: o.switches.contains("podcast")) else { print(usage); return 2 }
            print(p.id)
            return 0
        }
        if what == "list" {
            for p in Project.all() { print("\(p.id)  \(p.name)  (\(p.count(p.sync(with: SessionSummary.all(in: Session.root)).entries.count)))") }
            return 0
        }
        guard o.positional.count >= 2, let p = findProject(o.positional[1]) else { print("No such project. See `theseus project list`."); return 2 }
        let rest = Array(o.positional.dropFirst(2))
        switch what {
        case "add":
            for path in rest where !Project.put(sessionAt: URL(fileURLWithPath: path).standardizedFileURL, in: p.id) {
                print("Not a session: \(path)")
                return 2
            }
            print("\(p.name): \(p.count(p.index.entries.count))")
        case "index":
            let index = p.searchable(p.sync(with: SessionSummary.all(in: Session.root)))
            print(Prompts.recallIndex(index))
            FileHandle.standardError.write(Data("\(index.entries.count) sessions, \(index.entries.flatMap(\.topics).count) topics, \(Prompts.recallIndex(index).wordCount) words\n".utf8))
        case "ask":
            let answers = ProjectAnswers(p, config: EngineConfig(researchModel: o.value("model") ?? EngineConfig.defaultResearchModel,
                                                                 mapModel: o.value("map-model") ?? EngineConfig.defaultMapModel))
            for q in rest {
                let before = answers.cost
                let c = await answers.ask(q)
                print("Q: \(q)\nA: \(c.headline)\n   \(c.detail)")
                for m in c.moments ?? [] { print("   [\(m.label())] line \(m.line)\(m.speaker.map { ", \($0)" } ?? ""): “\(m.quote)”") }
                print(String(format: "   %.1f s, $%.3f\n", c.latency ?? 0, answers.cost - before))
            }
            print(String(format: "Project total: $%.3f", answers.cost))
        default:
            print(usage)
            return 2
        }
        return 0
    }

    /// Points the command at another session library. False when no --library was given.
    static func useLibrary(_ o: Options) -> Bool {
        guard let l = o.value("library") else { return false }
        Session.libraryOverride = URL(fileURLWithPath: l).standardizedFileURL
        return true
    }

    /// By id or by name.
    static func findProject(_ s: String) -> Project? { Project.find(s) ?? Project.all().first { $0.name == s } }
}
