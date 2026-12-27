import SwiftUI
import UniformTypeIdentifiers

// Importing recordings: the sheet that confirms what was added, and the box at the bottom of the sidebar.

extension View {
    /// The import sheet and dropping recordings anywhere on the window.
    func importsRecordings(_ app: AppModel) -> some View { modifier(ImportsRecordings(app: app)) }
}

private struct ImportsRecordings: ViewModifier {
    @ObservedObject var app: AppModel
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .dropDestination(for: URL.self) { urls, _ in app.addFiles(urls) } isTargeted: { targeted = $0 }
            .overlay {
                if targeted {
                    Label("Import Recordings", systemImage: "waveform.badge.plus")
                        .font(.title2)
                        .padding(Space.large)
                        .glassEffect(.regular, in: .rect(cornerRadius: Corner.card))
                        .allowsHitTesting(false)
                }
            }
            .sheet(isPresented: Binding(get: { !app.importDrafts.isEmpty }, set: { if !$0 { app.importDrafts = [] } })) {
                ImportSheet(app: app)
            }
    }
}

// MARK: - The sheet

/// A recording that was added and isn't confirmed yet.
struct ImportDraft: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    var title: String
    var date = Date()
    /// nil while the file is being read.
    var seconds: Double?
    /// Why it can't be imported.
    var problem: String?

    init(_ url: URL) {
        self.url = url
        title = url.deletingPathExtension().lastPathComponent
    }
}

/// What will be imported, before anything is spent: a title and the day for each recording, and what it takes in all.
private struct ImportSheet: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    /// The languages the recognizer on this Mac supports, as the session pickers list them.
    @ObservedObject private var choices = LanguageChoices.shared

    private var good: [ImportDraft] { app.importDrafts.filter { $0.problem == nil } }
    private var several: Bool { app.importDrafts.count > 1 }

    var body: some View {
        Form {
            if several {
                Section("Recordings to Import") { ForEach($app.importDrafts) { $draft in row($draft) } }
            } else {
                Section("Recording to Import") { ForEach($app.importDrafts) { $draft in fields($draft) } }
            }
            Section {
                Picker("Language", selection: $app.importLanguage) {
                    ForEach(choices.list(with: app.importLanguage)) { Text($0.listName).tag($0) }
                }
                .help(several ? "What is spoken in these recordings. Import recordings in another language separately." : "What is spoken in this recording. Its map and claims are written in it too.")
                if !app.projects.isEmpty {
                    Picker("Project", selection: $app.importProject) {
                        Text("None").tag(String?.none)
                        ForEach(app.projects) { Text($0.name).tag(String?.some($0.id)) }
                    }
                    .help(several ? "Their sessions go in this project when they are ready." : "Its session goes in this project when it is ready.")
                }
            }
            Section {
                LabeledContent("Time", value: known ? ImportWords.about(seconds: usual.seconds) : "…")
                LabeledContent("Cost", value: known ? ImportWords.about(dollars: usual.dollars) : "…")
            } footer: {
                Text("You get the transcript, the map and a list of claims to check. The recording stays where it is and isn’t uploaded; its transcript is sent to Claude.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .scrollIndicators(app.importDrafts.count > 6 ? .automatic : .never)   // it is as tall as its contents until then
        .frame(width: 560)
        .frame(maxHeight: 640)
        .fixedSize(horizontal: false, vertical: true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(good.count > 1 ? "Import \(good.count) Recordings" : "Import") { app.confirmImport() }
                    .disabled(good.isEmpty || !known)
            }
        }
    }

    /// The only recording: one line for each thing to check.
    @ViewBuilder private func fields(_ draft: Binding<ImportDraft>) -> some View {
        if let problem = draft.wrappedValue.problem {
            unreadable(draft.wrappedValue, problem)
        } else {
            TextField("Title", text: draft.title)
            DatePicker("Recorded", selection: draft.date, in: ...Date.now)
            LabeledContent("Length", value: draft.wrappedValue.seconds.map(ImportWords.length) ?? "…")
        }
    }

    /// One of several: one line each, so the time and cost of all of them stay in sight.
    private func row(_ draft: Binding<ImportDraft>) -> some View {
        HStack(spacing: Space.medium) {
            if let problem = draft.wrappedValue.problem {
                unreadable(draft.wrappedValue, problem)
                Spacer(minLength: 0)
            } else {
                TextField("Title", text: draft.title).labelsHidden().multilineTextAlignment(.leading)
                DatePicker("Recorded", selection: draft.date, in: ...Date.now, displayedComponents: .date).labelsHidden().fixedSize()
                Text(draft.wrappedValue.seconds.map(ImportWords.length) ?? "…")
                    .monospacedDigit().foregroundStyle(.secondary)
                    .frame(width: 80, alignment: .trailing)
            }
            Button { app.importDrafts.removeAll { $0.id == draft.wrappedValue.id } } label: {
                Label("Leave Out", systemImage: "minus.circle").labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help("Don’t import this one")
        }
    }

    private func unreadable(_ draft: ImportDraft, _ problem: String) -> some View {
        Label {
            VStack(alignment: .leading) {
                Text(draft.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(problem).font(.callout).foregroundStyle(.secondary)
            }
        } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red) }
    }

    private var known: Bool { !good.isEmpty && good.allSatisfy { $0.seconds != nil } }
    private var usual: (seconds: Double, dollars: Double) {
        good.compactMap(\.seconds).map(ImportRunner.usual).reduce((0, 0)) { ($0.0 + $1.seconds, $0.1 + $1.dollars) }
    }
}

// MARK: - The box in the sidebar

/// At the bottom of the sidebar, only while there is something to show: how the current import is doing. A click lists all.
struct ImportsBox: View {
    @ObservedObject var app: AppModel
    @ObservedObject var queue: ImportQueue

    var body: some View {
        if !queue.items.isEmpty {
            Button { app.showsImports.toggle() } label: {
                Group {
                    if let runner = queue.runner { RunningLine(runner: runner, queue: queue) } else { IdleLine(queue: queue) }
                }
                .padding(Space.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Show all imports")
            .popover(isPresented: $app.showsImports, arrowEdge: .trailing) { ImportsList(app: app, queue: queue) }
        }
    }
}

private struct RunningLine: View {
    @ObservedObject var runner: ImportRunner
    let queue: ImportQueue

    var body: some View {
        let waiting = queue.items.filter { $0.state == .waiting && $0.id != queue.current }.count
        VStack(alignment: .leading, spacing: Space.small) {
            Text(runner.session.meta.title).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
            ProgressView(value: runner.progress).accessibilityLabel("Import progress")
            HStack {
                Text(ImportWords.short(runner, live: queue.liveSession)).lineLimit(1)
                Spacer(minLength: Space.small)
                if waiting > 0 { Text("\(waiting) more").fixedSize() }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Nothing is running: recordings are ready, stopped, or held back.
private struct IdleLine: View {
    let queue: ImportQueue

    var body: some View {
        let ready = queue.items.filter { $0.state == .finished }, stopped = queue.items.filter { $0.state == .stopped }
        let held = queue.items.count - ready.count - stopped.count
        VStack(alignment: .leading, spacing: Space.small) {
            if held > 0 {
                line(queue.liveSession ? "Imports go on when you stop listening" : "\(held) import\(held == 1 ? "" : "s") paused", "pause.circle", .secondary)
            }
            if !stopped.isEmpty {
                line(stopped.count == 1 ? "“\(stopped[0].title)” stopped" : "\(stopped.count) imports stopped", "exclamationmark.triangle.fill", .red)
            }
            if !ready.isEmpty {
                line(ready.count == 1 ? "“\(ready[0].title)” is ready" : "\(ready.count) recordings are ready", "checkmark.circle.fill", .green)
            }
        }
    }

    private func line(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label { Text(text).lineLimit(2) } icon: { Image(systemName: symbol).foregroundStyle(color) }
            .labelStyle(.symbolAndText)
            .font(.callout)
    }
}

/// Every import with where it is and the buttons that fit.
private struct ImportsList: View {
    @ObservedObject var app: AppModel
    @ObservedObject var queue: ImportQueue

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Imports").font(.headline).accessibilityAddTraits(.isHeader).padding(Space.large)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(queue.items) { item in
                        Group {
                            if item.id == queue.current, let runner = queue.runner {
                                RunningRow(item: item, runner: runner, app: app, queue: queue)
                            } else {
                                IdleRow(item: item, app: app, queue: queue)
                            }
                        }
                        .padding(.horizontal, Space.large).padding(.vertical, Space.medium)
                        if item.id != queue.items.last?.id { Divider().padding(.leading, Space.large) }
                    }
                }
            }
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 420)
    }
}

private struct RunningRow: View {
    let item: ImportItem
    @ObservedObject var runner: ImportRunner
    let app: AppModel
    let queue: ImportQueue

    var body: some View {
        ImportRow(title: runner.session.meta.title, symbol: "waveform", color: .accentColor, detail: ImportWords.long(runner, live: queue.liveSession), project: app.project(of: item)) {
            ProgressView(value: runner.progress).accessibilityLabel("Import progress")
        } buttons: {
            if item.state == .paused {
                icon("Resume", "play.fill", "Go on with the imports") { queue.resume(item.id) }
            } else {
                icon("Pause", "pause.fill", "Pause the imports") { queue.pause(item.id) }
            }
            icon("Cancel", "xmark", "Stop, and move the unfinished session to the Trash. The recording stays where it is.") { queue.remove(item.id) }
        }
    }
}

private struct IdleRow: View {
    let item: ImportItem
    let app: AppModel
    let queue: ImportQueue

    var body: some View {
        switch item.state {
        case .finished:
            ImportRow(title: item.title, symbol: "checkmark.circle.fill", color: .green, detail: "Ready", project: app.project(of: item)) {} buttons: {
                Button("Open") { app.openImport(item) }.controlSize(.small)
                icon("Remove", "xmark", "Take it off this list. The session stays in the sidebar.") { queue.remove(item.id) }
            }
        case .stopped:
            ImportRow(title: item.title, symbol: "exclamationmark.triangle.fill", color: .red, detail: item.problem ?? "It stopped.", project: app.project(of: item)) {} buttons: {
                Button("Try Again") { queue.retry(item.id) }.controlSize(.small)
                icon("Remove", "xmark", "Take it off this list and move the unfinished session to the Trash. The recording stays where it is.") { queue.remove(item.id) }
            }
        case .waiting:
            ImportRow(title: item.title, symbol: "clock", color: .secondary, detail: "Waiting · \(ImportWords.length(item.seconds))", project: app.project(of: item)) {} buttons: {
                icon("Cancel", "xmark", "Don’t import this one. The recording stays where it is.") { queue.remove(item.id) }
            }
        case .paused:   // paused when Theseus was closed, or while someone listens
            ImportRow(title: item.title, symbol: "pause.circle", color: .secondary, detail: "Paused", project: app.project(of: item)) {} buttons: {
                icon("Resume", "play.fill", "Go on with the imports") { queue.resume(item.id) }
                icon("Cancel", "xmark", "Stop, and move the unfinished session to the Trash. The recording stays where it is.") { queue.remove(item.id) }
            }
        }
    }
}

@MainActor
private func icon(_ title: String, _ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) { Label(title, systemImage: symbol).labelStyle(.iconOnly).frame(width: 20, height: 20).contentShape(.rect) }
        .buttonStyle(.borderless)
        .help(help)
}

private struct ImportRow<Progress: View, Buttons: View>: View {
    let title: String, symbol: String, color: Color, detail: String
    /// Where its session goes, or is.
    let project: Project?
    @ViewBuilder let progress: Progress
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(alignment: .top, spacing: Space.medium) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.small) {
                Text(title).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle).help(title)
                progress
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let project {
                    Label(project.name, systemImage: "folder").labelStyle(.symbolAndText)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Space.small) { buttons }
        }
    }
}

/// Under the cards of a session that is still being made, where a live one says "Listening".
struct ImportingLine: View {
    @ObservedObject var queue: ImportQueue

    var body: some View {
        if let runner = queue.runner { Going(runner: runner, live: queue.liveSession) } else { line("Not finished. See Imports in the sidebar.") }
    }
    private struct Going: View {
        @ObservedObject var runner: ImportRunner
        let live: Bool
        var body: some View { line(ImportWords.long(runner, live: live)) }
    }
}
@MainActor
private func line(_ text: String) -> some View {
    Label { Text(text).foregroundStyle(.secondary).lineLimit(1) } icon: { Image(systemName: "waveform.badge.plus").foregroundStyle(.tint) }
        .labelStyle(.symbolAndText)
        .font(.subheadline)
        .help(text)
}

// MARK: - Words

@MainActor
enum ImportWords {
    static func length(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded())
        return m < 1 ? "\(Int(seconds.rounded())) s" : m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }
    static func about(seconds: Double) -> String { seconds < 60 ? "Less than a minute" : "About " + length(seconds) }
    static func about(dollars: Double) -> String { dollars < 0.05 ? "Less than 5 cents" : String(format: "About $%.2f", dollars) }

    /// "About 3 min left", or why it isn't moving.
    static func short(_ r: ImportRunner, live: Bool) -> String {
        switch r.status {
        case .paused, .ready: return live ? "Paused while you listen" : "Paused"
        case .waiting: return "Can’t reach Claude, trying again"
        case .cancelled: return "Cancelling…"
        default: return left(r)
        }
    }
    static func long(_ r: ImportRunner, live: Bool) -> String {
        switch r.status {
        case .paused, .ready: return live ? "Paused while you listen. It goes on by itself." : "Paused"
        case .waiting(let why): return why + " Theseus tries again by itself."
        case .working: return stage(r) + " · " + left(r).lowercased()
        default: return short(r, live: live)
        }
    }

    private static func left(_ r: ImportRunner) -> String {
        guard let s = r.secondsLeft else { return "Starting…" }
        return s < 60 ? "Less than a minute left" : "About \(length(s)) left"
    }
    static func stage(_ r: ImportRunner) -> String {
        switch r.stage {
        case .transcribing: return "Transcribing"
        case .topics: return "Finding the topics"
        case .points: return "Adding the points"
        case .tidying: return "Tidying the map"
        case .claims: return "Looking for claims to check"
        case .done: return "Ready"
        }
    }
}
