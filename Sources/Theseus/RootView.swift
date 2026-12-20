import AppKit
import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppModel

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
        // Focus mode: while listening the sidebar steps aside so the map gets the room. If you open it
        // yourself while listening, it stays open.
        .onChange(of: app.isListening) { _, listening in
            if listening {
                if columns != .detailOnly { columnsBeforeFocus = columns; withAnimation { columns = .detailOnly } }
            } else if let before = columnsBeforeFocus {
                columnsBeforeFocus = nil
                if columns == .detailOnly { withAnimation { columns = before } }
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
    @State private var question = ""
    @FocusState private var askFocused: Bool
    @AppStorage("showTranscript") private var showTranscript = false
    /// True while focus mode has hidden the transcript; it comes back on pause.
    @State private var transcriptHiddenForFocus = false

    var body: some View {
        HSplitView {
            CardsColumn(session: session)
                .frame(minWidth: 330, idealWidth: 370, maxWidth: 520)
            ArgumentMapPanel(session: session)
                .frame(minWidth: 420, maxWidth: .infinity)
                .layoutPriority(1)
            if showTranscript {
                TranscriptPanel(session: session, transcriber: transcriber)
                    .frame(minWidth: 240, idealWidth: 300, maxWidth: 420)
            }
        }
        .overlay(alignment: .top) { AskBanner(session: session) }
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
        .navigationTitle(SessionSummary.displayTitle(title: session.meta.title, centralQuestion: session.map.centralQuestion))
        .toolbar { toolbar }
        .onChange(of: app.focusAskRequest) { askFocused = true }
        .onChange(of: app.isListening) { _, listening in
            if listening, showTranscript {
                transcriptHiddenForFocus = true
                withAnimation { showTranscript = false }
            } else if !listening, transcriptHiddenForFocus {
                transcriptHiddenForFocus = false
                withAnimation { showTranscript = true }
            }
        }
        .onChange(of: showTranscript) { _, shown in if shown { transcriptHiddenForFocus = false } }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { app.toggleListening() } label: {
                // Fixed width and inner padding so the button doesn't jump or squeeze as it
                // switches between Listen / Starting… / Pause / Replaying.
                HStack(spacing: 6) {
                    Image(systemName: app.isListening ? "pause.fill" : "mic.fill")
                        .frame(width: 14)
                    Text(listenTitle).lineLimit(1).fixedSize()
                }
                .font(.body.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .frame(minWidth: 112)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .tint(app.isListening ? .red : .accentColor)
            .disabled(app.ending)
            .help("Start or pause listening (⌘L)")
        }
        ToolbarItem(placement: .navigation) {
            Button { app.end() } label: {
                if app.ending {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Finishing…") }
                } else {
                    Label("End", systemImage: "stop.fill").labelStyle(.titleAndIcon)
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .disabled(!app.canEnd)
            .help("End the session: stop listening, finish the map and show the recap (⇧⌘E)")
        }
        // Only shown while listening or when something is happening or wrong; when paused and idle
        // the Listen button already says so.
        if StatusIndicator.hasNews(session: session, transcriber: transcriber, listening: app.isListening) {
            ToolbarItem(placement: .status) {
                HStack(spacing: 8) {
                    if app.isListening { LevelMeter(level: transcriber.level).frame(width: 36, height: 5) }
                    StatusIndicator(session: session, transcriber: transcriber)
                }
                .padding(.horizontal, 12)
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Picker("Cards", selection: Binding(get: { session.meta.proactivity }, set: { session.setProactivity($0) })) {
                ForEach(Proactivity.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .help("How often Theseus shows cards on its own. Eager also points out gaps in reasoning. Direct questions always work.")

            TextField("Ask Theseus", text: $question, prompt: Text("Ask Theseus…  ⌘K"))
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)
                .focused($askFocused)
                .onSubmit {
                    let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !q.isEmpty else { return }
                    session.addUtterance(q, source: .typed, forceAsk: true)
                    question = ""
                }

            Button { showRecap = true } label: { Label("Recap", systemImage: "doc.text.magnifyingglass") }
                .help("One-screen recap: topics, what was agreed or contested, what was checked (⌘R)")
            Button { showOutline = true } label: { Label("Outline", systemImage: "list.bullet.rectangle") }
                .help("Session title and outline")
            Toggle(isOn: $showTranscript) { Label("Transcript", systemImage: "text.quote") }
                .help(showTranscript ? "Hide transcript" : "Show transcript")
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
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                // Primary/secondary rather than white, so the meter shows in light mode too
                // (an invisible track looked like empty space in the status pill).
                Capsule().fill(.secondary.opacity(0.35))
                Capsule().fill(.primary.opacity(0.8)).frame(width: max(2, g.size.width * CGFloat(level)))
            }
        }
        .animation(.linear(duration: 0.1), value: level)
    }
}

/// One compact status: a dot (grey idle, green fine, blue working, orange/red trouble) and a few words.
/// Details are in the tooltip, so a stalled assistant is still obvious without four pills on screen.
struct StatusIndicator: View {
    @ObservedObject var session: Session
    @ObservedObject var transcriber: Transcriber

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let (color, text) = summary(ctx.date)
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(text).font(.caption).foregroundStyle(color == .red ? Color.red : Color.secondary).lineLimit(1)
            }
            .fixedSize()
            .help(details(ctx.date))
        }
    }

    private var hasError: Bool { Self.hasError(session) }

    static func hasError(_ session: Session) -> Bool {
        guard let at = session.lastErrorAt else { return false }
        return at > (session.lastOkAt ?? .distantPast)
    }

    static func hasNews(session: Session, transcriber: Transcriber, listening: Bool) -> Bool {
        if listening || hasError(session) { return true }
        if case .error = transcriber.state { return true }
        if case .starting = transcriber.state { return true }
        return session.researchState == .working || session.mapState == .working || !session.pendingQuestions.isEmpty
    }

    private func summary(_ now: Date) -> (Color, String) {
        if case .error(let m) = transcriber.state { return (.red, "Microphone: \(m)") }
        if hasError, let e = session.lastError { return (.red, e) }
        var busy: [String] = []
        if session.researchState == .working { busy.append("researching") }
        if !session.pendingQuestions.isEmpty { busy.append("answering") }
        if session.mapState == .working { busy.append("updating map") }
        if !busy.isEmpty { return (.blue, busy.joined(separator: ", ").capitalizedFirst + "…") }
        switch transcriber.state {
        case .listening, .replaying:
            if transcriber.level > 0.35, let t = transcriber.lastHeardAt, now.timeIntervalSince(t) > 20 {
                return (.orange, "Hearing sound but no words")
            }
            return (.green, "Ready")
        case .starting: return (.yellow, "Starting…")
        default: return (.gray, session.lines.isEmpty ? "Not listening" : "Paused")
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

struct AskBanner: View {
    @ObservedObject var session: Session
    var body: some View {
        if session.askArmedUntil != nil {
            Label("Listening for your question…", systemImage: "ear")
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(Capsule().fill(Color.accentColor))
                .foregroundStyle(.white)
                .padding(.top, 70)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

struct OutlineSheet: View {
    @ObservedObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var title = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Session").font(.headline)
            TextField("Title", text: $title).textFieldStyle(.roundedBorder)
            Text("Outline or agenda (optional)").font(.headline)
            Text("Theseus uses this to set the central question of the argument map and to judge when the discussion drifts off track. Markdown exported from Google Docs works.")
                .font(.callout).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.body.monospaced())
                .frame(minHeight: 260)
                .border(Color.secondary.opacity(0.3))
            HStack {
                Button("Load file…") {
                    let p = NSOpenPanel()
                    p.allowedContentTypes = [.plainText, .init(filenameExtension: "md") ?? .plainText]
                    if p.runModal() == .OK, let u = p.url, let t = try? String(contentsOf: u, encoding: .utf8) { text = t }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    if !title.isEmpty { session.rename(title) }
                    session.setOutline(text)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 600)
        .onAppear {
            text = session.meta.outline
            title = session.meta.title
        }
    }
}
