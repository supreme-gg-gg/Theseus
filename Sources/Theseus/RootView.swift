import AppKit
import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openSettings) private var openSettings

    @State private var columns: NavigationSplitViewVisibility = .all
    /// Sidebar state before focus mode, restored on pause. nil when focus mode didn't change it.
    @State private var columnsBeforeFocus: NavigationSplitViewVisibility?

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SessionSidebar(session: app.session)
                .safeAreaBar(edge: .bottom) { ImportsBox(app: app, queue: app.imports) }
                .navigationSplitViewColumnWidth(min: 240, ideal: 260, max: 360)
        } detail: {
            if let p = app.shownProject {
                ProjectPage(project: p, answers: app.answers(of: p), filer: app.filer).id(p.id)
            } else {
                SessionView(session: app.session, transcriber: app.transcriber)
                    .id(app.session.dir.path)
            }
        }
        .sheet(item: $app.exporting) { EpisodeExportView(target: $0) }
        .importsRecordings(app)
        .onChange(of: app.showsImports) { _, shown in if shown, columns == .detailOnly { columns = .all } }
        .sheet(item: $app.projectSheet) { sheet in
            switch sheet {
            case .edit(let p, let adding): ProjectEditSheet(project: p, adding: adding)
            case .addSessions(let p, let ticked): AddSessionsSheet(project: p, chosen: ticked)
            }
        }
        .confirmationDialog("Delete “\(app.deletingProject?.name ?? "")”?",
                            isPresented: Binding(get: { app.deletingProject != nil }, set: { if !$0 { app.deletingProject = nil } })) {
            Button("Delete Project", role: .destructive) { if let p = app.deletingProject { app.trash(p) }; app.deletingProject = nil }
        } message: {
            Text("The project and its answers go to the Trash. Its sessions stay in your list.")
        }
        // `--show recap|outline|export|settings|ask|researching|project|add-sessions|new-project|moment|moment-preview|name-speaker` opens that on launch, for screenshots with `--record-frames`; `project:<steps>` is in ProjectTour.swift.
        .task {
            guard let i = CommandLine.arguments.firstIndex(of: "--show"), i + 1 < CommandLine.arguments.count else { return }
            try? await Task.sleep(for: .seconds(1))
            switch CommandLine.arguments[i + 1] {
            case "recap": app.showRecapRequest += 1
            case "outline": app.showOutlineRequest += 1
            case "export": app.exportEpisode()
            case "settings": openSettings()
            case "ask": app.session.beginAsk(flush: {})
            case "project": app.openProject = app.projects.first?.id
            case "add-sessions":
                app.openProject = app.projects.first?.id
                app.projectSheet = app.projects.first.map { .addSessions($0, ticked: Set(app.library.filter { app.project(of: $0) == nil }.prefix(2).map(\.path))) }
            case "new-project": app.projectSheet = .edit(nil)
            case "moment":   // the first place an answer on the first project's page points to
                if let m = app.projects.first.flatMap({ app.answers(of: $0).answers.last { $0.moments?.isEmpty == false }?.moments?.first }) { app.open(m) }
            case "researching": app.session.playbackResearching("Co-op graduates earn more than other graduates")
            case let it where it.hasPrefix("project:"): await app.showProject(String(it.dropFirst(8)))
            default: break
            }
        }
        // Focus mode: while listening the sidebar steps aside so the map gets the room. If you open it
        // yourself while listening, it stays open.
        .onChange(of: app.isListening) { _, listening in
            if listening {
                if columns != .detailOnly { columnsBeforeFocus = columns; withAnimation(.unlessReduced(reduceMotion, .default)) { columns = .detailOnly } }
            } else if let before = columnsBeforeFocus {
                columnsBeforeFocus = nil
                if columns == .detailOnly { withAnimation(.unlessReduced(reduceMotion, .default)) { columns = before } }
            }
        }
    }
}

struct SessionView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var session: Session
    @ObservedObject var transcriber: Transcriber
    @State private var showOutline = false
    @State private var showRecap = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("showTranscript") private var showTranscript = false
    @AppStorage(PodcastMode.key) private var podcastMode = false
    /// True while focus mode has hidden the transcript; it comes back on pause.
    private var transcriptHiddenForFocus: Bool {
        get { app.transcriptHiddenForFocus }
        nonmutating set { app.transcriptHiddenForFocus = newValue }
    }

    var body: some View {
        HSplitView {
            CardsColumn(session: session, transcriber: transcriber)
                .frame(minWidth: 300, idealWidth: 370, maxWidth: 520)
            ArgumentMapPanel(session: session)
                .frame(minWidth: 340, maxWidth: .infinity)
                .layoutPriority(1)
            // A plain pane, not `.inspector`: in this window (macOS 27.0) an inspector's layout never settles and
            // AppKit stops the app ("more Update Constraints in Window passes than there are views").
            if showTranscript {
                TranscriptPanel(session: session, transcriber: transcriber)
                    .frame(minWidth: 240, idealWidth: 300, maxWidth: 420)
            }
        }
        // Keeps the panes from starting under the sidebar. There its width was counted twice, and in a small window the
        // sidebar and its buttons were pushed off the left edge.
        .padding(.leading, 1)
        .sheet(isPresented: $showOutline) { OutlineSheet(session: session) }
        .sheet(isPresented: $showRecap) {
            RecapView(recap: session.recap, cost: session.estimatedCost,
                      episode: app.isListening ? nil : app.openEpisode,
                      shareTitle: app.needsEndToShare ? "End and Share…" : "Share Session…",
                      share: session.lines.isEmpty || app.ending || app.importingOpenSession ? nil : {
                          if app.canEnd { showRecap = false }   // End shows the finished recap, with Share in it
                          app.shareOpenSession()
                      },
                      session: session.meta.id, project: app.project(id: session.meta.project))
        }
        .onChange(of: app.showRecapRequest) { showRecap = true }
        .onAppear { if app.recapOnOpen { app.recapOnOpen = false; showRecap = true } }
        .onChange(of: app.showOutlineRequest) { showOutline = true }
        .navigationTitle(windowTitle)
        .navigationSubtitle(projectName)
        .toolbar { toolbar }
        .onChange(of: app.isListening) { _, listening in
            if listening, showTranscript {
                transcriptHiddenForFocus = true
                withAnimation(.unlessReduced(reduceMotion, .default)) { showTranscript = false }
            } else if !listening, transcriptHiddenForFocus {
                transcriptHiddenForFocus = false
                withAnimation(.unlessReduced(reduceMotion, .default)) { showTranscript = true }
            }
        }
        .onChange(of: showTranscript) { _, shown in if shown { transcriptHiddenForFocus = false } }
    }

    /// The session's own name, or when it was. The central question is the map's header, so it isn't repeated here.
    private var windowTitle: String {
        SessionSummary.isAutoTitle(session.meta.title)
            ? session.meta.createdAt.formatted(.dateTime.month(.abbreviated).day().hour().minute())
            : session.meta.title
    }

    /// The project it is in, unless the button back to that project says so already.
    private var projectName: String {
        guard let p = app.project(of: session.summary), p.id != app.projectToGoBackTo?.id else { return "" }
        return p.name
    }

    // Plain system items: the toolbar draws their shape, size and hover. Each is also a menu command.
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if let p = app.projectToGoBackTo {
            ToolbarItem(placement: .navigation) {
                Button { app.backToProject() } label: { Label { Text(p.name).lineLimit(1).frame(maxWidth: 160) } icon: { Image(systemName: "chevron.backward") } }
                    .labelStyle(.titleAndIcon)
                    .accessibilityLabel("Back to \(p.name)")
                    .help("Back to “\(p.name)” (⌘[)")
            }
            ToolbarSpacer(.fixed, placement: .navigation)
        }
        ToolbarItem(placement: .navigation) {
            Button { app.toggleListening() } label: {
                Label(listenTitle, systemImage: app.isListening ? "pause.fill" : podcastMode ? "record.circle" : "mic.fill")
            }
            .labelStyle(.titleAndIcon)
            .buttonStyle(.glassProminent)
            .disabled(app.ending || app.importingOpenSession)
            .help(app.importingOpenSession ? "You can listen once this recording is imported" : app.listenCommand + " (⌘L)")
        }
        ToolbarSpacer(.fixed, placement: .navigation)
        ToolbarItem(placement: .navigation) {
            Button { app.end() } label: {
                Label(app.ending ? "Finishing…" : "End", systemImage: "stop.fill")
            }
            .labelStyle(.titleAndIcon)
            .buttonStyle(.glass)
            .disabled(!app.canEnd)
            .help("End the session: stop listening, finish the map and show the recap (⇧⌘E)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { showRecap = true } label: { Label("Recap", systemImage: "doc.text.magnifyingglass") }
                .help("One-screen recap: topics, what was agreed or contested, what was checked (⌘R)")
            Button { showOutline = true } label: { Label("Outline", systemImage: "list.bullet.rectangle") }
                .help("Session title and outline (⌥⌘O)")
            Toggle(isOn: $showTranscript) { Label("Transcript", systemImage: "text.quote") }
                .help(showTranscript ? "Hide transcript (⌃⌘T)" : "Show transcript (⌃⌘T)")
        }
    }

    private var listenTitle: String {
        if app.recorder.isOn { return "Pause" }   // audio is saved from the first moment, before speech recognition is ready
        switch transcriber.state {
        case .off, .error: return podcastMode ? "Record" : "Listen"
        case .starting: return "Starting…"
        case .listening: return "Pause"
        case .replaying: return "Replaying"
        }
    }
}

struct LevelMeter: View {
    var level: Float
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                // Primary/secondary rather than white, so the meter shows in light mode too
                // (an invisible track looked like empty space in the status pill).
                Capsule().fill(.secondary.opacity(0.35))
                Capsule().fill(.primary.opacity(0.8)).frame(width: max(2, g.size.width * CGFloat(level)))
            }
        }
        .animation(.unlessReduced(reduceMotion, .linear(duration: 0.1)), value: level)
    }
}

/// One compact status, always in the same place under the cards. A problem takes the words' place, but the
/// microphone's symbol stays, so it's clear whether Theseus still hears you. Details are in the tooltip.
struct StatusIndicator: View {
    @ObservedObject var session: Session
    @ObservedObject var transcriber: Transcriber
    @ObservedObject var recorder: EpisodeRecorder

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            // Paused only when there is something to go on with; a past session that is just open isn't.
            let mic = MicStatus(transcriber, paused: session.linesAddedHere > 0, at: ctx.date)
            Group {
                if let recording, case .failed = recording {
                    StatusLine(mic: .off, work: nil, recording: recording)   // nothing else matters as much
                } else if case .error(let m) = transcriber.state {
                    // The recording doesn't depend on speech recognition, so it may be fine: say so first.
                    if let recording {
                        HStack(spacing: Space.medium) {
                            StatusLine(mic: .off, work: nil, recording: recording).fixedSize()
                            problem("Not transcribing: \(m)", symbol: "mic.slash.fill")
                        }
                    } else {
                        problem("Microphone: \(m)", symbol: "mic.slash.fill")
                    }
                } else if hasError, let e = session.lastError {
                    HStack(spacing: Space.small) {
                        if let recording {
                            StatusLine(mic: .off, work: nil, recording: recording).fixedSize()
                        } else {
                            Image(systemName: mic.symbol).foregroundStyle(mic.color).accessibilityLabel(mic.title)
                        }
                        problem(e, symbol: "exclamationmark.triangle.fill")
                    }
                } else {
                    StatusLine(mic: mic, work: WorkStatus(session), recording: recording)
                }
            }
            .font(.subheadline)
            .help(details(ctx.date))
        }
    }

    private var recording: RecordingStatus? {
        switch recorder.state {
        case .off: return nil
        case .starting, .recording: return .recording(recorder.seconds)
        case .silent: return .silent
        case .failed(let why): return .failed(why)
        }
    }

    private func problem(_ text: String, symbol: String) -> some View {
        Label { Text(text).foregroundStyle(.secondary).lineLimit(1) } icon: { Image(systemName: symbol).foregroundStyle(.red) }
            .labelStyle(.symbolAndText)
    }

    private var hasError: Bool {
        guard let at = session.lastErrorAt else { return false }
        return at > (session.lastOkAt ?? .distantPast)
    }

    private func details(_ now: Date) -> String {
        func s(_ w: WorkState) -> String { w == .working ? "working" : w == .error ? "error" : "ok" }
        var out = "Research: \(s(session.researchState)) · Answers: \(s(session.answerState)) · Map: \(s(session.mapState))"
        if let r = recording { out = r.title + "\n" + out }
        if case .error(let m) = transcriber.state { out += "\nMicrophone: \(m)" }
        if let t = transcriber.lastHeardAt { out += "\nLast heard \(Int(now.timeIntervalSince(t))) s ago" }
        if let e = session.lastError { out += "\nLast error: \(e)" }
        return out
    }
}

/// The header of each panel (cards, map, transcript): one style and one height, with the panel's controls on the right.
struct PanelHeader<Title: View, Controls: View>: View {
    @ViewBuilder let title: Title
    @ViewBuilder let controls: Controls

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.small) {
                title.font(.headline).lineLimit(1)
                Spacer(minLength: Space.medium)
                controls
            }
            .padding(.horizontal, Space.large)
            .frame(height: 44)
            Divider()
        }
    }
}

struct OutlineSheet: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var session: Session
    @State private var project: String?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var title = ""
    /// What earlier sessions of the project left open, before anything was said in this one.
    @State private var leftOpen: [LeftOpen] = []
    @State private var allOpen = false
    private static let shownOpen = 4

    var body: some View {
        Form {
            Section("Session") {
                TextField("Title", text: $title)
                if !app.projects.isEmpty {
                    Picker("Project", selection: $project) {
                        Text("None").tag(String?.none)
                        ForEach(app.projects) { Text($0.name).tag(String?.some($0.id)) }
                    }
                }
            }
            if !leftOpen.isEmpty {
                Section("Left Open in Earlier Sessions") {
                    ForEach(allOpen ? leftOpen : Array(leftOpen.prefix(Self.shownOpen))) { q in
                        LabeledContent {
                            let added = Outline.lines(text).contains(q.question)
                            Button(added ? "Added" : "Add") { add(q) }
                                .disabled(added)
                                .help("Add this question to the outline")
                                .accessibilityLabel("\(added ? "Added" : "Add"): \(q.question)")
                        } label: {
                            Text(q.question)
                            Text(q.entry.episodeAndDay)
                        }
                    }
                    if leftOpen.count > Self.shownOpen, !allOpen {
                        Button("Show All \(leftOpen.count)") { allOpen = true }.buttonStyle(.link)
                    }
                }
            }
            Section {
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .frame(minHeight: 240)
                    .accessibilityLabel("Outline")
                Button("Load File…", action: loadFile)
            } header: {
                Text("Outline or Agenda")
            } footer: {
                Text("Optional. Theseus uses it to set the central question of the argument map and to judge when the discussion drifts off track. Markdown exported from Google Docs works.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
            }
        }
        .onAppear {
            text = session.meta.outline
            title = session.meta.title
            project = app.project(of: session.summary)?.id
        }
        .task(id: project) { leftOpen = session.lines.isEmpty ? await LeftOpen.all(in: project, before: session.meta.id) : [] }
        .onReceive(app.tourStep) { s in
            if s.name == "open", let q = leftOpen.dropFirst(s.n).first { add(q) } else if s.name == "save" { save() }
        }
    }

    private func add(_ q: LeftOpen) {
        text = text.trimmingCharacters(in: .newlines) + (text.isEmpty ? "" : "\n") + "- \(q.question)\n"
    }

    private func save() {
        if !title.isEmpty { session.rename(title) }
        session.setOutline(text)
        if project != app.project(of: session.summary)?.id { app.put(session.summary, in: app.project(id: project)) }
        dismiss()
    }

    private func loadFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.plainText, .init(filenameExtension: "md") ?? .plainText]
        if p.runModal() == .OK, let u = p.url, let t = try? String(contentsOf: u, encoding: .utf8) { text = t }
    }
}
