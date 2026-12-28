import SwiftUI

/// API key (paste, test, save to the Keychain, remove), card frequency, the last chat's cost, and the app's version.
struct SettingsView: View {
    @EnvironmentObject var app: PhoneModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cardFrequency") private var frequency = CardFrequency.balanced.rawValue
    @AppStorage(SessionLanguage.defaultsKey) private var language = SessionLanguage.english.id
    /// The languages the recognizer on this iPhone supports.
    @ObservedObject private var choices = LanguageChoices.shared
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
                    Picker("Default Language", selection: $language) {
                        ForEach(choices.list(with: SessionLanguage.saved(language))) { Text($0.listName).tag($0.id) }
                    }
                } header: {
                    Text("Speech")
                } footer: {
                    Text("The language new chats start in. For one chat in another language, choose it under Listen. A chat is transcribed on this iPhone in its language, and its cards and topics are written in it. The speech model for a language downloads the first time. Experimental languages haven’t been tried in real conversations yet.")
                }

                Section("About") {
                    LabeledContent("Version", value: Self.version).textSelection(.enabled)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    /// The release this copy is, such as "1.2.0 (42)", as `tools/build-label.sh` wrote it into Info.plist.
    private static let version: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] ?? "?") (\(info["CFBundleVersion"] ?? "?"))"
    }()

    private var keySource: String {
        ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]?.isEmpty == false ? "From the environment" : "Saved in Keychain"
    }

    private func test() async {
        testState = .testing
        if let error = await ClaudeClient.testKey() { testState = .failed(error) } else { testState = .ok }
    }
}
