import AppKit

extension TestLaunch {
    /// `--import-steps "drop:/tmp/a.mp3|/tmp/b.mp3,until:read,shot:sheet,import,until:map,shot:map"`: what a person would do to
    /// import recordings, one step after another, for tests (only with `--record-frames`). Each step calls what its button
    /// calls. What happened is added to `import-steps.txt` in the frames folder as it happens, with the seconds since launch.
    ///
    /// - `drop:PATH|PATH`: drops files on the window. `title:N=TEXT`: the title of the N-th in the sheet. `import`: its button.
    /// - `list`, `hide-list`: the list of imports. `pause`, `resume`, `remove:N`, `retry:N`, `open:N`: its buttons, for the N-th.
    /// - `session:N`: a click on the N-th import's session in the sidebar.
    /// - `listen:on|off`: the Listen button (pass `--input-file`, so the microphone isn't used). `new`: New Session.
    /// - `close-window`: its close button. `dock`: a click on the Dock icon. `quit`: Quit.
    /// - `offline:on|off`: Claude can't be reached. `notice`: a click on the last notification (test launches show none).
    /// - `until:WHAT`: waits, up to 10 minutes, for `read` (the sheet knows every length), `lines`, `topics`, `map` (points are
    ///   coming in), `paused`, `waiting` (to try again), `working`, `ready:N` or `stopped:N` (that many), `told` (a notification).
    /// - `shot:NAME`: the window as it looks now as `shot-NAME.png`, and a sheet or the list as `shot-NAME-1.png`.
    /// - `wait:SECONDS`, `state`.
    @MainActor
    static func runImportSteps(_ app: AppModel) async {
        let args = CommandLine.arguments, began = Date()
        guard let dir = framesDir, let i = args.firstIndex(of: "--import-steps"), i + 1 < args.count else { return }
        let imports = app.imports, log = dir.appendingPathComponent("import-steps.txt")
        func say(_ s: String) { Files.append(String(format: "%5.1f  %@\n", Date().timeIntervalSince(began), s), to: log) }
        func state() -> String {
            let items = imports.items.map { i in
                guard i.id == imports.current, let r = imports.runner else { return "\(i.title): \(i.state.rawValue)\(i.problem.map { " (\($0))" } ?? "")" }
                return "\(i.title): \(r.status), \(r.stage.rawValue), \(Int(r.progress * 100))%, \(r.session.lines.count) lines, \(r.session.map.nodes.count) nodes"
            }
            return (items.isEmpty ? "no imports" : items.joined(separator: "; ")) + " | open: \(app.session.summary.displayTitle), \(app.session.lines.count) lines\(app.isListening ? ", listening" : "")\(imports.keepsAwake ? ", keeps the Mac awake" : "")\(NSApp.windows.contains { $0.isVisible && $0.frame.width > 600 } ? "" : ", no window")"
        }
        func item(_ n: String) -> ImportItem? { Int(n).flatMap { imports.items.indices.contains($0 - 1) ? imports.items[$0 - 1] : nil } }
        func reached(_ what: String, _ n: Int) -> Bool {
            let r = imports.runner
            switch what {
            case "read": return !app.importDrafts.isEmpty && app.importDrafts.allSatisfy { $0.seconds != nil || $0.problem != nil }
            case "lines": return (r?.session.lines.count ?? 0) > 0
            case "topics": return !(r?.session.map.topics.isEmpty ?? true)
            case "map": return (r?.session.map.nodes.count ?? 0) > 8
            case "paused": return r?.status == .paused
            case "waiting": if case .waiting = r?.status { return true } else { return false }
            case "working": return r?.status == .working
            case "ready": return imports.items.filter { $0.state == .finished }.count >= n
            case "stopped": return imports.items.filter { $0.state == .stopped }.count >= n
            case "told": return !ImportNotice.shared.told.isEmpty
            default: return true
            }
        }
        say("start: " + state())
        try? await Task.sleep(for: .seconds(1.5))
        for step in args[i + 1].split(separator: ",") {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init), value = parts.count > 1 ? parts[1] : ""
            switch parts[0] {
            case "wait": try? await Task.sleep(for: .seconds(Double(value) ?? 1))
            case "drop": app.addFiles(value.split(separator: "|").map { URL(fileURLWithPath: String($0)) })
            case "title":
                let t = value.split(separator: "=", maxSplits: 1).map(String.init)
                if t.count == 2, let n = Int(t[0]), app.importDrafts.indices.contains(n - 1) { app.importDrafts[n - 1].title = t[1] }
            case "import": app.confirmImport()
            case "list", "hide-list": app.showsImports = parts[0] == "list"
            case "pause": if let c = imports.items.first(where: { $0.state == .waiting }) { imports.pause(c.id) }
            case "resume": if let c = imports.items.first(where: { $0.state == .paused }) { imports.resume(c.id) }
            case "remove": if let c = item(value) { imports.remove(c.id) }
            case "retry": if let c = item(value) { imports.retry(c.id) }
            case "open": if let c = item(value) { app.openImport(c) }
            case "session": if let c = item(value), let d = imports.folder(of: c), let s = SessionSummary.load(dir: d) { app.open(s) }
            case "listen": if app.isListening != (value == "on") { app.toggleListening() }
            case "new": app.newSession()
            case "close-window": NSApp.windows.first { !$0.isSheet && $0.frame.width > 600 }?.close()
            case "dock": app.showWindow()
            case "quit": say("quit: " + state()); NSApp.terminate(nil)
            case "offline": ClaudeClient.standIn = value == "on" ? { _ in throw LLMError(kind: .network, message: "Can't reach the Claude API.") } : nil
            case "notice": if let n = ImportNotice.shared.told.last { say("notice: \(n.title): \(n.text)"); ImportNotice.shared.open(n.path) }
            case "until":
                let w = value.split(separator: ":").map(String.init), n = w.count > 1 ? Int(w[1]) ?? 1 : 1
                let limit = Date().addingTimeInterval(600)
                while !reached(w[0], n), Date() < limit { try? await Task.sleep(for: .milliseconds(100)) }
                if !reached(w[0], n) { say("NEVER \(value)") }
            case "shot":
                for n in 1...4 { try? FileManager.default.removeItem(at: dir.appendingPathComponent("panel-\(n).png")) }
                try? await Task.sleep(for: .milliseconds(1500))   // pictures are taken twice a second
                let frames = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("f") && $0.hasSuffix(".png") }.sorted()
                func keep(_ from: String, _ to: String) {
                    let to = dir.appendingPathComponent(to)
                    try? FileManager.default.removeItem(at: to)
                    try? FileManager.default.copyItem(at: dir.appendingPathComponent(from), to: to)
                }
                if frames.count > 1 { keep(frames[frames.count - 2], "shot-\(value).png") }   // the last may still be being written
                for n in 1...3 { keep("panel-\(n).png", "shot-\(value)-\(n).png") }
            case "state": break
            default: say("unknown step")
            }
            await Task.yield()
            say("\(step): \(state())")
        }
        say("done")
    }
}
