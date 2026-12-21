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
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 360)
        } detail: {
            SessionView(session: app.session, transcriber: app.transcriber)
                .id(app.session.dir.path)
        }
        // `--show recap|outline|settings|ask` opens that on launch, for screenshots with `--record-frames`.
        .task {
            guard let i = CommandLine.arguments.firstIndex(of: "--show"), i + 1 < CommandLine.arguments.count else { return }
            try? await Task.sleep(for: .seconds(1))
            switch CommandLine.arguments[i + 1] {
            case "recap": app.showRecapRequest += 1
            case "outline": app.showOutlineRequest += 1
            case "settings": openSettings()
            case "ask": app.session.beginAsk(flush: {})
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
    /// True while focus mode has hidden the transcript; it comes back on pause.
    @State private var transcriptHiddenForFocus = false

    var body: some View {
        HSplitView {
            CardsColumn(session: session, transcriber: transcriber)
                .frame(minWidth: 330, idealWidth: 370, maxWidth: 520)
            ArgumentMapPanel(session: session)
                .frame(minWidth: 420, maxWidth: .infinity)
                .layoutPriority(1)
            // A plain pane, not `.inspector`: in this window (macOS 27.0) an inspector's layout never settles and
            // AppKit stops the app ("more Update Constraints in Window passes than there are views").
            if showTranscript {
                TranscriptPanel(session: session, transcriber: transcriber)
                    .frame(minWidth: 240, idealWidth: 300, maxWidth: 420)
            }
        }
        .sheet(isPresented: $showOutline) { OutlineSheet(session: session) }
        .sheet(isPresented: $showRecap) {
            RecapView(recap: session.recap, cost: session.estimatedCost,
                      shareTitle: app.needsEndToShare ? "End and Share…" : "Share Session…",
                      share: session.lines.isEmpty || app.ending ? nil : {
                          if app.canEnd { showRecap = false }   // End shows the finished recap, with Share in it
                          app.shareOpenSession()
                      })
        }
        .onChange(of: app.showRecapRequest) { showRecap = true }
        .onChange(of: app.showOutlineRequest) { showOutline = true }
        .navigationTitle(windowTitle)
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

    // Plain system items: the toolbar draws their shape, size and hover. Each is also a menu command.
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { app.toggleListening() } label: {
                Label(listenTitle, systemImage: app.isListening ? "pause.fill" : "mic.fill")
            }
            .labelStyle(.titleAndIcon)
            .buttonStyle(.glassProminent)
            .disabled(app.ending)
            .help(app.isListening ? "Pause listening (⌘L)" : "Start listening (⌘L)")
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
        switch transcriber.state {
        case .off, .error: return "Listen"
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

/// One compact status, always in the same place: a symbol (its shape says the state, not only its colour) and a
/// few words. Details are in the tooltip, so a stalled assistant is still obvious without four pills on screen.
struct StatusIndicator: View {
    @ObservedObject var session: Session
    @ObservedObject var transcriber: Transcriber

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let (symbol, color, text) = summary(ctx.date)
            HStack(spacing: Space.small) {
                Image(systemName: symbol).foregroundStyle(color).frame(width: 14).accessibilityHidden(true)
                Text(text).foregroundStyle(.secondary).lineLimit(1)
            }
            .font(.subheadline)
            .help(details(ctx.date))
        }
    }

    private var hasError: Bool { Self.hasError(session) }

    static func hasError(_ session: Session) -> Bool {
        guard let at = session.lastErrorAt else { return false }
        return at > (session.lastOkAt ?? .distantPast)
    }

    private func summary(_ now: Date) -> (String, Color, String) {
        if case .error(let m) = transcriber.state { return ("mic.slash.fill", .red, "Microphone: \(m)") }
        if hasError, let e = session.lastError { return ("exclamationmark.triangle.fill", .red, e) }
        var busy: [String] = []
        if session.researchState == .working { busy.append("researching") }
        if !session.pendingQuestions.isEmpty { busy.append("answering") }
        if session.mapState == .working { busy.append("updating map") }
        if !busy.isEmpty { return ("ellipsis.circle.fill", .blue, busy.joined(separator: ", ").capitalizedFirst + "…") }
        switch transcriber.state {
        case .listening, .replaying:
            if transcriber.level > 0.35, let t = transcriber.lastHeardAt, now.timeIntervalSince(t) > 20 {
                return ("exclamationmark.triangle.fill", .orange, "Hearing sound but no words")
            }
            return ("waveform", .green, "Listening")
        case .starting: return ("hourglass", .secondary, "Starting…")
        default: return (session.lines.isEmpty ? "mic" : "pause.circle", .secondary, session.lines.isEmpty ? "Not listening" : "Paused")
        }
    }

    private func details(_ now: Date) -> String {
        func s(_ w: WorkState) -> String { w == .working ? "working" : w == .error ? "error" : "ok" }
        var out = "Research: \(s(session.researchState)) · Answers: \(s(session.answerState)) · Map: \(s(session.mapState))"
        if let t = transcriber.lastHeardAt { out += "\nLast heard \(Int(now.timeIntervalSince(t))) s ago" }
        if let e = session.lastError { out += "\nLast error: \(e)" }
        return out
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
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
    @ObservedObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var title = ""

    var body: some View {
        Form {
            Section("Session") {
                TextField("Title", text: $title)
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
                Button("Save") {
                    if !title.isEmpty { session.rename(title) }
                    session.setOutline(text)
                    dismiss()
                }
            }
        }
        .onAppear {
            text = session.meta.outline
            title = session.meta.title
        }
    }

    private func loadFile() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.plainText, .init(filenameExtension: "md") ?? .plainText]
        if p.runModal() == .OK, let u = p.url, let t = try? String(contentsOf: u, encoding: .utf8) { text = t }
    }
}
