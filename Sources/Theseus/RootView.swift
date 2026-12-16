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

    var body: some View {
        VStack(spacing: 0) {
            TopBar(session: session, transcriber: transcriber, showOutline: $showOutline)
            Divider()
            HSplitView {
                CardsColumn(session: session)
                    .frame(minWidth: 330, idealWidth: 400, maxWidth: 520)
                ArgumentMapPanel(session: session)
                    .frame(minWidth: 480, maxWidth: .infinity)
                TranscriptPanel(session: session, transcriber: transcriber)
                    .frame(minWidth: 240, idealWidth: 300, maxWidth: 420)
            }
        }
        .overlay(alignment: .top) { AskBanner(session: session) }
        .sheet(isPresented: $showOutline) { OutlineSheet(session: session) }
        .navigationTitle(session.meta.title)
    }
}

// MARK: - Top bar: listen control, status, proactivity, ask field

struct TopBar: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var session: Session
    @ObservedObject var transcriber: Transcriber
    @Binding var showOutline: Bool
    @State private var question = ""
    @FocusState private var askFocused: Bool

    var body: some View {
        HStack(spacing: 14) {
            listenButton
            StatusStrip(session: session, transcriber: transcriber)
            Spacer(minLength: 8)

            Picker("Proactive", selection: Binding(get: { session.meta.proactivity }, set: { session.setProactivity($0) })) {
                ForEach(Proactivity.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .frame(width: 170)
            .help("How often Theseus offers cards on its own. Direct questions always work.")

            TextField("Ask Theseus…  (⌘K, or say “Hey Theseus”)", text: $question)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 220, maxWidth: 360)
                .focused($askFocused)
                .onSubmit {
                    let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !q.isEmpty else { return }
                    session.addUtterance(q, source: .typed, forceAsk: true)
                    question = ""
                }
                .onChange(of: app.focusAskRequest) { askFocused = true }

            Menu {
                Button("Outline / agenda…") { showOutline = true }
                Divider()
                Button("New session") { app.newSession() }
                Menu("Open recent") {
                    ForEach(Session.list().prefix(15)) { m in
                        Button(m.title) { app.open(m.id) }
                    }
                }
                Button("Open run folder…") { app.pickRunFolder() }
                Divider()
                Button("Replay transcript file…") { app.pickTranscriptForReplay() }
                Button("Replay audio file…") { app.pickAudioForReplay() }
                Picker("Replay speed", selection: $app.replaySpeed) {
                    Text("1×").tag(1.0); Text("2×").tag(2.0); Text("4×").tag(4.0); Text("8×").tag(8.0)
                }
                if app.replayingTranscript || transcriber.state == .replaying {
                    Button("Stop replay") { app.stopReplay() }
                }
                Divider()
                Text("Tokens this run: \(session.usage.input + session.usage.cacheRead) in (\(session.usage.cacheRead) cached), \(session.usage.output) out")
                Button("Reveal session folder") { NSWorkspace.shared.activateFileViewerSelecting([session.dir]) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 36)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var listenButton: some View {
        Button {
            app.toggleListening()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: app.isListening ? "pause.fill" : "mic.fill")
                Text(listenTitle).fontWeight(.semibold)
                LevelMeter(level: transcriber.level).frame(width: 46, height: 8)
            }
            .padding(.horizontal, 4)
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

/// Always-visible health of each part, so a stalled assistant is obvious immediately.
struct StatusStrip: View {
    @ObservedObject var session: Session
    @ObservedObject var transcriber: Transcriber

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 10) {
                pill("Mic", micColor(ctx.date), micDetail(ctx.date))
                pill("Research", color(session.researchState), session.researchState == .working ? "searching…" : session.meta.proactivity == .off ? "off" : nil)
                pill("Answers", color(session.answerState), session.pendingQuestions.isEmpty ? nil : "\(session.pendingQuestions.count) pending")
                pill("Map", color(session.mapState), session.mapState == .working ? "updating…" : nil)
                if let err = session.lastError, let at = session.lastErrorAt, at > (session.lastOkAt ?? .distantPast) {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .lineLimit(1)
                        .frame(maxWidth: 260, alignment: .leading)
                        .help(err)
                }
            }
        }
    }

    private func pill(_ name: String, _ c: Color, _ detail: String?) -> some View {
        HStack(spacing: 5) {
            Circle().fill(c).frame(width: 9, height: 9)
            Text(name).font(.caption.weight(.semibold))
            if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(Color.secondary.opacity(0.12)))
    }

    private func color(_ s: WorkState) -> Color {
        switch s {
        case .idle: return session.lastOkAt == nil ? .gray : .green
        case .working: return .blue
        case .error: return .red
        }
    }

    private func micColor(_ now: Date) -> Color {
        switch transcriber.state {
        case .off: return .gray
        case .starting: return .yellow
        case .error: return .red
        case .listening, .replaying:
            // Amber if the mic hears sound but nothing has been transcribed for a while.
            if transcriber.level > 0.35, let t = transcriber.lastHeardAt, now.timeIntervalSince(t) > 20 { return .orange }
            return .green
        }
    }

    private func micDetail(_ now: Date) -> String? {
        switch transcriber.state {
        case .error(let m): return m
        case .off: return "off"
        case .starting: return "starting"
        case .listening, .replaying:
            let device = transcriber.onDevice ? "on-device" : "server"
            guard let t = transcriber.lastHeardAt else { return device }
            let s = Int(now.timeIntervalSince(t))
            return s < 3 ? "\(device) · hearing" : "\(device) · \(s)s ago"
        }
    }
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
