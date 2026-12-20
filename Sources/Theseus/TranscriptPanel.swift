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
                            LineRow(line: line, start: session.meta.createdAt,
                                    speaker: line.speaker.map { session.displayName($0) }, speakerID: line.speaker,
                                    rename: line.speaker.map { raw in { session.nameSpeaker(raw, as: $0) } })
                                .id(line.n)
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
    var speaker: String? = nil
    /// The raw label ("Speaker 1"): picks the colour, so a renamed speaker keeps theirs.
    var speakerID: String? = nil
    /// Renames this line's speaker everywhere in the session.
    var rename: ((String) -> Void)? = nil
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("L\(line.n)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 34, alignment: .trailing)
            VStack(alignment: .leading, spacing: 1) {
                if let speaker {
                    Button(speaker) { newName = speaker; renaming = true }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.speaker(speakerID ?? speaker))
                        .help("Rename this speaker")
                        .popover(isPresented: $renaming) {
                            HStack {
                                TextField("Name", text: $newName).frame(width: 160)
                                    .onSubmit { rename?(newName); renaming = false }
                                Button("Rename") { rename?(newName); renaming = false }
                            }
                            .padding(10)
                        }
                }
                Text(line.text)
                    .font(.callout)
                    .foregroundStyle(line.ask ? Color.accentColor : Color.primary)
                    .textSelection(.enabled)
                Text(meta).font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }

    private var meta: String {
        var s = line.elapsed(since: start)
        if line.source != .mic { s += " · \(line.source.rawValue)" }
        if line.ask { s += " · asked Theseus" }
        return s
    }
}

struct SettingsView: View {
    @AppStorage("micSetup") private var micSetup = Transcriber.MicSetup.shared.rawValue
    @AppStorage("speakerLabels") private var speakerLabels = true
    @AppStorage("inputDevice") private var inputDevice = ""
    @AppStorage("maxVisibleCards") private var maxVisible = 4
    @AppStorage("proactiveCardLifetime") private var lifetime: Double = 180
    @AppStorage("reasoningNotes") private var reasoningNotes = true
    @AppStorage("model.research") private var researchModel = EngineConfig.defaultResearchModel
    @AppStorage("model.map") private var mapModel = EngineConfig.defaultMapModel
    @State private var apiKey = ""
    @State private var source = "…"
    /// Test key, as on the phone: nil before a test, "" while testing, "ok", or the error.
    @State private var testResult: String?

    var body: some View {
        Form {
            Section("Claude API key") {
                SecureField("sk-ant-…", text: $apiKey)
                HStack {
                    Button("Save and test") {
                        Keychain.saveKey(apiKey, account: Keychain.anthropicAccount)
                        apiKey = ""
                        refresh()
                        test()
                    }
                    .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Test key") { test() }
                    Button("Remove key", role: .destructive) {
                        Keychain.saveKey("", account: Keychain.anthropicAccount)
                        testResult = nil
                        refresh()
                    }
                    Spacer()
                    Text("In use: \(source)").foregroundStyle(.secondary)
                }
                switch testResult {
                case nil: EmptyView()
                case "": HStack { ProgressView().controlSize(.small); Text("Testing…").foregroundStyle(.secondary) }
                case "ok": Label("The key works.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                case let error?: Label(error, systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.caption)
                }
                Text("Without a saved key, Theseus uses ANTHROPIC_API_KEY (when launched from Terminal) or an `ant auth login` sign-in.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Microphones") {
                Picker("Input", selection: $inputDevice) {
                    Text("System default").tag("")
                    ForEach(Transcriber.inputDeviceNames(), id: \.self) { Text($0).tag($0) }
                }
                Picker("Setup", selection: $micSetup) {
                    Text("One shared microphone").tag(Transcriber.MicSetup.shared.rawValue)
                    Text("A microphone for each person").tag(Transcriber.MicSetup.separate.rawValue)
                }
                .pickerStyle(.radioGroup)
                if micSetup == Transcriber.MicSetup.shared.rawValue {
                    Toggle("Label speakers (on-device, up to 4 voices)", isOn: $speakerLabels)
                    Text("Theseus tells voices apart as Speaker 1, Speaker 2, …; click a name in the transcript to rename it. The voice model downloads from Hugging Face the first time.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Choose an audio interface with one input channel per person. Each channel is transcribed on its own and labelled Mic 1, Mic 2, …; click a name in the transcript to rename it.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Changes apply the next time you press Listen.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Cards") {
                Stepper("Cards on screen at once: \(maxVisible)", value: $maxVisible, in: 1...8)
                Stepper("Unpinned cards fade after \(Int(lifetime)) s", value: $lifetime, in: 30...600, step: 15)
                Toggle("Reasoning notes", isOn: $reasoningNotes)
                Text("Points out a step in an argument that doesn’t seem to follow. A suggestion, not a checked fact: dismiss any you don’t find useful. Only shown when Cards in the toolbar is set to Eager.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Ask directly: say “Hey Theseus, …”, press ⌃⌥Space and speak, or type in the Ask box (⌘K).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            // DEV ONLY: model choice is for testing; remove for production (see README, "Developer-only UI").
            Section("Developer: models") {
                TextField("Research model", text: $researchModel)
                TextField("Map and triage model", text: $mapModel)
                Text("Defaults: \(EngineConfig.defaultResearchModel) for research, \(EngineConfig.defaultMapModel) for the map.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .padding()
        .task { refresh() }
    }

    private func test() {
        testResult = ""
        Task { testResult = await ClaudeClient.testKey() ?? "ok" }
    }

    private func refresh() {
        Task { source = await Credentials.shared.describe() }
    }
}
