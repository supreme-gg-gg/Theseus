import SwiftUI

/// API key (paste, test, save to the Keychain, remove), card frequency, and the last chat's cost.
struct SettingsView: View {
    @EnvironmentObject var app: PhoneModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cardFrequency") private var frequency = CardFrequency.balanced.rawValue
    @AppStorage(SessionLanguage.defaultsKey) private var language = SessionLanguage.english.id
    @State private var key = ""
    @State private var confirmRemove = false
    @State private var testState: TestState = .idle

    enum TestState: Equatable { case idle, testing, ok, failed(String) }

    var body: some View {
        NavigationStack {
            Form {
                if let reason = app.settingsReason {
                    Section { Label(reason, systemImage: "key").font(.subheadline) }
                }
                Section {
                    if app.hasKey && key.isEmpty {
                        LabeledContent("API key", value: keySource)
                        Button("Test Key") { Task { await test() } }
                        Button("Remove Key…", role: .destructive) { confirmRemove = true }
                        .confirmationDialog("Remove the saved API key?", isPresented: $confirmRemove, titleVisibility: .visible) {
                        Button("Remove Key", role: .destructive) {
                            Keychain.saveKey("", account: Keychain.anthropicAccount)
                            app.refreshKey()
                            testState = .idle
                        }
                        }
                    } else {
                        SecureField("Paste your Claude API key", text: $key)
                            .textContentType(.password)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Button("Save and Test") {
                            Keychain.saveKey(key, account: Keychain.anthropicAccount)
                            key = ""
                            app.refreshKey()
                            Task { await test() }
                        }
                        .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    switch testState {
                    case .idle: EmptyView()
                    case .testing: HStack { ProgressView(); Text("Testing…").foregroundStyle(.secondary) }
                    case .ok: Label { Text("The key works.") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    case .failed(let e): ErrorLabel(text: e)
                    }
                } header: {
                    Text("Claude API Key")
                } footer: {
                    Text("Create one at [console.anthropic.com](https://console.anthropic.com/settings/keys). It is kept in this phone's Keychain and only sent to the Claude API.")
                }

                Section {
                    Picker("Card Frequency", selection: $frequency) {
                        ForEach(CardFrequency.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                } footer: {
                    Text("Balanced: checks up to 18 claims an hour on its own and lists the rest for you to check. Quiet: only lists them. Off: only answers to questions you ask.")
                }

                if let last = app.library.first(where: { $0.costUSD != nil }), let cost = last.costUSD {
                    Section("Cost") {
                        LabeledContent("Last chat", value: String(format: "$%.2f", cost))
                        Text("Estimated from token and search counts. A chat stops making unprompted cards at $2.50.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section {
                    NavigationLink {
                        LanguageListView(selection: $language)
                    } label: {
                        LabeledContent("Language", value: SessionLanguage.saved(language).listName)
                    }
                } header: {
                    Text("Speech")
                } footer: {
                    Text("The language a new chat is spoken in. It is transcribed on this iPhone, and the cards and topics are written in it. A chat is in one language and keeps the one it started in. The speech model for a language downloads the first time.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private var keySource: String {
        ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]?.isEmpty == false ? "From the environment" : "Saved in Keychain"
    }

    private func test() async {
        testState = .testing
        if let error = await ClaudeClient.testKey() { testState = .failed(error) } else { testState = .ok }
    }
}

/// Settings, Language: every language the recognizer on this iPhone supports, with a search field because the list
/// is long. The experimental ones are under their own heading.
struct LanguageListView: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var choices = LanguageChoices.shared
    @State private var query = ""

    var body: some View {
        let all = choices.list(with: SessionLanguage.saved(selection))
        let found = query.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(query) }
        let settled = found.filter { !$0.experimental }
        let experimental = SessionLanguage.grouped(found).experimental.flatMap(\.languages)   // the same order as the Mac's menu
        List {
            if !settled.isEmpty {
                Section { ForEach(settled) { row($0) } }
            }
            if !experimental.isEmpty {
                Section {
                    ForEach(experimental) { row($0) }
                } header: {
                    Text("Experimental")
                } footer: {
                    Text("These haven’t been tried in real conversations, and most have had only a short test. Cards, topics and the recap are written in the language; their labels are in it too where Theseus has the wording.")
                }
            }
        }
        .overlay { if found.isEmpty { ContentUnavailableView.search(text: query) } }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Language or Region")
        .navigationTitle("Language")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ language: SessionLanguage) -> some View {
        Button {
            selection = language.id
            dismiss()
        } label: {
            HStack {
                Text(language.name).foregroundStyle(Color.primary)   // the colour, not a button's primary style (its tint)
                Spacer()
                if language.id == selection {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(language.id == selection ? .isSelected : [])
    }
}
