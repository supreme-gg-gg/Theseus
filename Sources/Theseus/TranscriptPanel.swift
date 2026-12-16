import SwiftUI

struct TranscriptPanel: View {
    @ObservedObject var session: Session
    @ObservedObject var transcriber: Transcriber
    @State private var typed = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Transcript").font(.headline)
                Spacer()
                Text("\(session.lines.count) lines").font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(session.lines) { line in
                            LineRow(line: line, start: session.meta.createdAt).id(line.n)
                        }
                        if !transcriber.partial.isEmpty {
                            Text(transcriber.partial)
                                .font(.callout.italic())
                                .foregroundStyle(.secondary)
                                .id("partial")
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(12)
                }
                .onChange(of: session.lines.count) { withAnimation { proxy.scrollTo("bottom") } }
                .onChange(of: transcriber.partial) { proxy.scrollTo("bottom") }
            }
            Divider()
            // Type a line as if it were spoken: handy for testing without a mic.
            TextField("Type a line as if spoken…", text: $typed)
                .textFieldStyle(.roundedBorder)
                .padding(10)
                .onSubmit {
                    session.addUtterance(typed, source: .typed)
                    typed = ""
                }
        }
    }
}

struct LineRow: View {
    let line: TranscriptLine
    let start: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("L\(line.n)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 34, alignment: .trailing)
            VStack(alignment: .leading, spacing: 1) {
                Text(line.text)
                    .font(.callout)
                    .foregroundStyle(line.ask ? Color.accentColor : Color.primary)
                    .textSelection(.enabled)
                Text(meta).font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    private var meta: String {
        let secs = max(0, Int(line.at.timeIntervalSince(start)))
        var s = String(format: "%d:%02d:%02d", secs / 3600, (secs % 3600) / 60, secs % 60)
        if line.source != .mic { s += " · \(line.source.rawValue)" }
        if line.ask { s += " · asked Theseus" }
        return s
    }
}

struct SettingsView: View {
    @AppStorage("model") private var model = ClaudeClient.defaultModel
    @AppStorage("maxVisibleCards") private var maxVisible = 4
    @AppStorage("proactiveCardLifetime") private var lifetime: Double = 90
    @State private var apiKey = ""
    @State private var saved = false
    @State private var source = "…"

    var body: some View {
        Form {
            Section("Claude API") {
                SecureField("API key (sk-ant-…)", text: $apiKey)
                HStack {
                    Button("Save to Keychain") {
                        Keychain.saveAPIKey(apiKey)
                        apiKey = ""
                        saved = true
                        refresh()
                    }
                    if saved { Text("Saved").foregroundStyle(.green) }
                    Spacer()
                    Text("In use: \(source)").foregroundStyle(.secondary)
                }
                Text("Leave empty and save to remove the stored key. Without one, Theseus uses ANTHROPIC_API_KEY (when launched from Terminal) or an `ant auth login` sign-in.")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("Model", text: $model)
                Text("Default: \(ClaudeClient.defaultModel)").font(.caption).foregroundStyle(.secondary)
            }
            Section("Cards") {
                Stepper("Cards on screen at once: \(maxVisible)", value: $maxVisible, in: 1...8)
                Stepper("Unpinned proactive cards fade after \(Int(lifetime)) s", value: $lifetime, in: 30...600, step: 15)
            }
            Section("Asking Theseus") {
                Text("Global hotkey: ⌃⌥Space, then say your question. Or say “Hey Theseus, …”, or type in the Ask box (⌘K).")
                    .font(.callout)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .padding()
        .task { refresh() }
    }

    private func refresh() {
        Task { source = await Credentials.shared.describe() }
    }
}
