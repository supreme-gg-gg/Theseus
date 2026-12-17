import AppKit
import SwiftUI

struct RootView: View {
    @EnvironmentObject var app: AppModel

    var body: some View {
        SessionView(session: app.session, transcriber: app.transcriber)
            .id(app.session.meta.id)
    }
}

struct SessionView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var session: Session
    @ObservedObject var transcriber: Transcriber
    @State private var showOutline = false
    @AppStorage("showTranscript") private var showTranscript = false

    var body: some View {
        VStack(spacing: 0) {
            TopBar(session: session, transcriber: transcriber, showOutline: $showOutline, showTranscript: $showTranscript)
            Divider()
            HSplitView {
                CardsColumn(session: session)
                    .frame(minWidth: 280, idealWidth: 340, maxWidth: 460)
                ArgumentMapPanel(session: session)
                    .frame(minWidth: 420, maxWidth: .infinity)
                    .layoutPriority(1)
                if showTranscript {
                    TranscriptPanel(session: session, transcriber: transcriber)
                        .frame(minWidth: 240, idealWidth: 300, maxWidth: 420)
                }
            }
        }
        .overlay(alignment: .top) { AskBanner(session: session) }
        .sheet(isPresented: $showOutline) { OutlineSheet(session: session) }
        .navigationTitle(session.meta.title)
    }
}

// MARK: - Top bar: listen, status, how often cards appear, ask

struct TopBar: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var session: Session
    @ObservedObject var transcriber: Transcriber
    @Binding var showOutline: Bool
    @Binding var showTranscript: Bool
    @State private var question = ""
    @FocusState private var askFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            listenButton
            StatusIndicator(session: session, transcriber: transcriber)
            Spacer(minLength: 8)

            Picker("Cards", selection: Binding(get: { session.meta.proactivity }, set: { session.setProactivity($0) })) {
                ForEach(Proactivity.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .help("How often Theseus shows cards on its own. Direct questions always work.")

            TextField("Ask Theseus…", text: $question)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 200, maxWidth: 320)
                .focused($askFocused)
                .onSubmit {
                    let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !q.isEmpty else { return }
                    session.addUtterance(q, source: .typed, forceAsk: true)
                    question = ""
                }
                .onChange(of: app.focusAskRequest) { askFocused = true }

            Button { showTranscript.toggle() } label: { Image(systemName: "text.alignleft") }
                .buttonStyle(.borderless)
                .foregroundStyle(showTranscript ? Color.accentColor : Color.secondary)
                .help(showTranscript ? "Hide transcript" : "Show transcript")

            Menu {
                Button("Outline…") { showOutline = true }
                Divider()
                Button("New session") { app.newSession() }
                Menu("Open recent") {
                    ForEach(Session.list().prefix(15)) { m in
                        Button(m.title) { app.open(m.id) }
                    }
                }
                Divider()
                // DEV ONLY: remove this submenu for production (see README, "Developer-only UI").
                Menu("Developer") {
                    Button("Open run folder…") { app.pickRunFolder() }
                    Button("Replay transcript file…") { app.pickTranscriptForReplay() }
                    Button("Replay audio file…") { app.pickAudioForReplay() }
                    Picker("Replay speed", selection: $app.replaySpeed) {
                        Text("1×").tag(1.0); Text("2×").tag(2.0); Text("4×").tag(4.0); Text("8×").tag(8.0)
                    }
                    if app.replayingTranscript || transcriber.state == .replaying {
                        Button("Stop replay") { app.stopReplay() }
                    }
                    Divider()
                    Text(String(format: "Estimated cost so far: $%.2f", session.estimatedCost))
                    Button("Reveal session folder") { NSWorkspace.shared.activateFileViewerSelecting([session.dir]) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var listenButton: some View {
        Button {
            app.toggleListening()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: app.isListening ? "pause.fill" : "mic.fill")
                Text(listenTitle).fontWeight(.semibold)
                if app.isListening { LevelMeter(level: transcriber.level).frame(width: 40, height: 7) }
            }
            .padding(.horizontal, 2)
        }
        .buttonStyle(.borderedProminent)
        .tint(app.isListening ? .red : .accentColor)
        .controlSize(.large)
    }

    private var listenTitle: String {
        switch transcriber.state {
        case .off, .error: return "Start listening"
        case .starting: return "Starting…"
        case .listening: return "Listening"
        case .replaying: return "Replaying"
        }
    }
}

struct LevelMeter: View {
    var level: Float
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white).frame(width: max(2, g.size.width * CGFloat(level)))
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
            .frame(maxWidth: 300, alignment: .leading)
            .help(details(ctx.date))
        }
    }

    private var hasError: Bool {
        guard let at = session.lastErrorAt else { return false }
        return at > (session.lastOkAt ?? .distantPast)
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
                    session.meta.title = title.isEmpty ? session.meta.title : title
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
