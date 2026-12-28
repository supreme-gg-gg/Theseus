import SwiftUI

struct TranscriptPanel: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var session: Session
    let transcriber: Transcriber
    @State private var typed = ""
    /// People in the session's project, offered when naming a speaker.
    @State private var people: [String] = []
    /// The line a card's button pointed to, marked until another is.
    @State private var marked: Int?
    @AppStorage("showDeveloper") private var showDeveloper = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader { Text("Transcript") } controls: {
                Text("\(session.lines.count) lines").font(.subheadline).foregroundStyle(.secondary)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Space.small) {
                        ForEach(session.lines) { line in
                            LineRow(line: line, start: session.meta.createdAt,
                                    speaker: line.speaker.map { session.shownName($0) }, speakerID: line.speaker,
                                    rename: line.speaker.map { raw in { session.nameSpeaker(raw, as: $0) } }, people: people,
                                    imported: session.meta.importedFrom != nil && line.source == .replay)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background {
                                    if line.n == marked { RoundedRectangle(cornerRadius: Corner.node).fill(Color.accentColor.opacity(0.18)).padding(-4) }
                                }
                                .id(line.n)
                        }
                        TranscriptTail(pending: transcriber.pending, proxy: proxy)
                    }
                    .padding(Space.medium)
                }
                .onChange(of: session.lines.count) { if session.meta.importedFrom != nil, session.linesAddedHere == 0 { return }   // an import is read from the start
                    withAnimation(.unlessReduced(reduceMotion, .default)) { proxy.scrollTo("bottom") } }
                .onChange(of: app.jump, initial: true) { go(proxy) }
            }
            .onChange(of: session.meta.project, initial: true) { people = app.people(in: session.meta.project) }
            if showDeveloper {
                Divider()
                // Type a line as if it were spoken: handy for testing without a mic.
                TextField("Type a line as if spoken…", text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .padding(Space.medium)
                    .disabled(app.importingOpenSession)
                    .onSubmit {
                        session.addUtterance(typed, source: .typed)
                        typed = ""
                    }
            }
        }
    }
}

private extension TranscriptPanel {
    /// Shows the line a card pointed to, if it is in this session.
    func go(_ proxy: ScrollViewProxy) {
        guard let jump = app.jump, jump.path == SessionSummary.canonicalPath(session.dir) else { return }
        marked = jump.line
        Task {
            // A lazy list only guesses where a far line is, so it is asked again once the lines around it are laid out.
            for wait in [0, 150, 300] {
                try? await Task.sleep(for: .milliseconds(wait))
                proxy.scrollTo(jump.line, anchor: .center)
            }
            if app.jump == jump { app.jump = nil }   // done, or the panel would go back there each time it is shown
        }
    }
}

/// The line being said, in grey, and the bottom the transcript scrolls to. A view of its own: the words arriving
/// redraw this and keep the bottom in view, without going through every line above.
private struct TranscriptTail: View {
    @ObservedObject var pending: PendingWords
    let proxy: ScrollViewProxy

    var body: some View {
        if !pending.text.isEmpty {
            Text(pending.text)
                .font(.callout.italic())
                .foregroundStyle(.secondary)
                .id("partial")
        }
        Color.clear.frame(height: 1).id("bottom")
            .onChange(of: pending.text) { proxy.scrollTo("bottom") }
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
    /// Names to offer.
    var people: [String] = []
    /// From an imported recording: where the line came from needs no saying.
    var imported = false
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.small) {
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
                        .task {
                            guard TestLaunch.shows("name-speaker"), line.n == 1 else { return }
                            try? await Task.sleep(for: .seconds(2))
                            newName = speaker; renaming = true
                        }
                        .popover(isPresented: $renaming) {
                            VStack(alignment: .leading, spacing: Space.medium) {
                                HStack {
                                    TextField("Name", text: $newName).frame(width: 160)
                                        .onSubmit { rename?(newName); renaming = false }
                                    Button("Rename") { rename?(newName); renaming = false }
                                }
                                let others = people.filter { $0 != speaker }.prefix(6)
                                if !others.isEmpty {
                                    VStack(alignment: .leading, spacing: Space.small) {
                                        Text("In This Project").font(.caption).foregroundStyle(.secondary)
                                        ForEach(others, id: \.self) { name in
                                            Button { rename?(name); renaming = false } label: { Label(name, systemImage: "person") }
                                                .buttonStyle(.borderless)
                                        }
                                    }
                                }
                            }
                            .padding(Space.medium)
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
        if line.source != .mic, !imported { s += " · \(line.source.rawValue)" }
        if line.ask { s += " · asked Theseus" }
        return s
    }
}

struct SettingsView: View {
    @AppStorage("micSetup") private var micSetup = Transcriber.MicSetup.shared.rawValue
    @AppStorage("speakerLabels") private var speakerLabels = true
    @AppStorage("inputDevice") private var inputDevice = ""
    @AppStorage(PodcastMode.key) private var podcastMode = false
    @AppStorage("maxVisibleCards") private var maxVisible = 4
    @AppStorage("proactiveCardLifetime") private var lifetime: Double = 180
    @AppStorage("reasoningNotes") private var reasoningNotes = true
    @AppStorage(SessionLanguage.defaultsKey) private var language = SessionLanguage.english.id
    /// The languages the recognizer on this Mac supports.
    @ObservedObject private var choices = LanguageChoices.shared
    @AppStorage("model.research") private var researchModel = EngineConfig.defaultResearchModel
    @AppStorage("model.map") private var mapModel = EngineConfig.defaultMapModel
    /// Shows the Developer menu and the model choice. Off unless you work on Theseus.
    @AppStorage("showDeveloper") private var showDeveloper = false
    @State private var apiKey = ""
    @State private var confirmRemove = false
    @State private var source = "…"
    /// Test key, as on the phone: nil before a test, "" while testing, "ok", or the error.
    @State private var testResult: String?

    var body: some View {
        Form {
            Section {
                LabeledContent("In use", value: source)
                HStack {
                    SecureField("New key", text: $apiKey, prompt: Text("sk-ant-…"))
                    Button("Save and Test") {
                        Keychain.saveKey(apiKey, account: Keychain.anthropicAccount)
                        apiKey = ""
                        refresh()
                        test()
                    }
                    .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                HStack {
                    Button("Test Key") { test() }
                    Spacer()
                    Button("Remove Key…", role: .destructive) { confirmRemove = true }
                }
                .confirmationDialog("Remove the saved API key?", isPresented: $confirmRemove) {
                    Button("Remove Key", role: .destructive) {
                        Keychain.saveKey("", account: Keychain.anthropicAccount)
                        testResult = nil
                        refresh()
                    }
                } message: { Text("It is deleted from this Mac's Keychain. Theseus can't check claims or build the map without a key.") }
                switch testResult {
                case nil: EmptyView()
                case "": HStack { ProgressView().controlSize(.small); Text("Testing…").foregroundStyle(.secondary) }
                case "ok": Label { Text("The key works.") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                case let error?: ErrorLabel(text: error)
                }
            } header: {
                Text("Claude API Key")
            } footer: {
                Text("Without a saved key, Theseus uses ANTHROPIC_API_KEY (when launched from Terminal) or an `ant auth login` sign-in.")
                    .foregroundStyle(.secondary)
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
                Text("Changes apply the next time you press \(podcastMode ? "Record" : "Listen").").font(.caption).foregroundStyle(.secondary)
            }
            Section("Language") {
                Picker("New sessions are in", selection: $language) {
                    ForEach(choices.list(with: SessionLanguage.saved(language))) { Text($0.listName).tag($0.id) }
                }
                .onChange(of: language) { old, new in AppModel.shared?.session.defaultLanguageChanged(from: .saved(old), to: .saved(new)) }
                Text("To hold one session in another language, choose it in Session → Language before you start. Theseus transcribes the session in its language and writes its cards and map in it. The speech model for a language downloads the first time. Experimental languages haven’t been tried in real conversations yet. “Hey Theseus” works in English only: in other languages, hold ⌃⌥Space or type.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Podcast") {
                Toggle("Podcast mode", isOn: $podcastMode)
                Text("Records the audio of each session, so you can export it as an episode afterwards. The recording stays on this Mac, about 0.5 GB per hour for each microphone.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Cards") {
                Stepper("Cards on screen at once: \(maxVisible)", value: $maxVisible, in: 1...8)
                Stepper("Unpinned cards fade after \(Int(lifetime)) s", value: $lifetime, in: 30...600, step: 15)
                Toggle("Reasoning notes", isOn: $reasoningNotes)
                Text("Points out a step in an argument that doesn’t seem to follow. A suggestion, not a checked fact: dismiss any you don’t find useful. Only shown when the menu beside Cards is set to Eager.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Ask directly: hold ⌃⌥Space while you speak, say “Hey Theseus, …”, or type in the field under the cards (⌘K).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            // For developers only (DEVELOPER.md, "Developer-only UI"): the model choice is for testing.
            Section("Developer") {
                Toggle("Show developer tools", isOn: $showDeveloper)
                if showDeveloper {
                    TextField("Research model", text: $researchModel)
                    TextField("Map and triage model", text: $mapModel)
                    Text("Defaults: \(EngineConfig.defaultResearchModel) for research, \(EngineConfig.defaultMapModel) for the map.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: TestLaunch.isOn ? 1000 : nil)   // screenshots show every section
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
