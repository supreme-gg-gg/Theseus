import SwiftUI

/// API key (paste, test, save to the Keychain, remove), card frequency, and the last chat's cost.
struct SettingsView: View {
    @EnvironmentObject var app: PhoneModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cardFrequency") private var frequency = CardFrequency.normal.rawValue
    @State private var key = ""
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
                        Button("Test key") { Task { await test() } }
                        Button("Remove key", role: .destructive) {
                            Keychain.saveKey("", account: Keychain.anthropicAccount)
                            app.refreshKey()
                            testState = .idle
                        }
                    } else {
                        SecureField("Paste your Claude API key", text: $key)
                            .textContentType(.password)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        Button("Save and test") {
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
                    case .ok: Label("The key works.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    case .failed(let e): Label(e, systemImage: "xmark.octagon.fill").foregroundStyle(.red).font(.footnote)
                    }
                } header: {
                    Text("Claude API key")
                } footer: {
                    Text("Create one at console.anthropic.com. It is kept in this phone's Keychain and only sent to the Claude API.")
                }

                Section {
                    Picker("Cards", selection: $frequency) {
                        ForEach(CardFrequency.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Card frequency")
                } footer: {
                    Text("Normal: at most one card every 45 seconds. Quiet: fewer. Off: only answers to questions you ask.")
                }

                if let last = app.library.first(where: { $0.costUSD != nil }), let cost = last.costUSD {
                    Section("Cost") {
                        LabeledContent("Last chat", value: String(format: "$%.2f", cost))
                        Text("Estimated from token and search counts. A chat stops making unprompted cards at $2.50.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section("Speech") {
                    LabeledContent("Language", value: "English (on device)")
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

    /// One tiny call on the cheap model.
    private func test() async {
        testState = .testing
        let schema: [String: Any] = ["type": "object", "properties": ["ok": ["type": "boolean"]],
                                     "required": ["ok"], "additionalProperties": false]
        do {
            _ = try await ClaudeClient(model: EngineConfig.defaultMapModel).structured(
                system: "Reply with {\"ok\": true}.",
                input: PromptInput(intro: "", stableLines: "", recentLines: "", task: "Is this working?", cache: false),
                schema: schema, effort: .low)
            testState = .ok
        } catch {
            testState = .failed(error.localizedDescription)
        }
    }
}
