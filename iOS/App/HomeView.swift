import SwiftUI

/// Home: one big Listen button, then past chats grouped by day, newest first.
struct HomeView: View {
    @EnvironmentObject var app: PhoneModel
    @State private var query = ""
    @State private var path: [SessionSummary] = []
    /// Lowercased transcripts for search, by session folder: loaded off the main thread on the first search.
    @State private var transcripts: [String: String] = [:]
    @State private var deleting: SessionSummary?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ListenButton()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 24, leading: 0, bottom: 24, trailing: 0))
                }
                if app.library.isEmpty {
                    Section {
                        Text("Your chats appear here after you tap End: a one-screen recap, the topics, cards and transcript.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(groups, id: \.day) { group in
                    Section(group.title) {
                        ForEach(group.items) { s in
                            NavigationLink(value: s) { SessionRow(summary: s) }
                                .swipeActions {
                                    Button(role: .destructive) { deleting = s } label: { Label("Delete", systemImage: "trash") }
                                }
                        }
                    }
                }
            }
            .navigationTitle("Chats")
            .searchable(text: $query, prompt: "Search titles, topics, transcripts")
            .navigationDestination(for: SessionSummary.self) { s in
                SessionDetailView(summary: s).id("\(s.path) \(app.recapRequests)")
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { app.settingsReason = nil; app.showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                }
            }
            .onChange(of: app.recapFor) { _, s in
                if let s { path = [s]; app.recapFor = nil }
            }
            .refreshable { app.refreshLibrary() }
            // The same question as the chat's own Delete: it can't be undone on the phone.
            .confirmationDialog("Delete this chat?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { s in
                Button("Delete", role: .destructive) { app.delete(s); deleting = nil }
            } message: { _ in Text("Its recap, cards and transcript are removed from this phone.") }
            .task(id: query.isEmpty ? [] : app.library.map(\.path)) { await loadTranscripts() }
        }
    }

    private func loadTranscripts() async {
        let missing = app.library.map(\.path).filter { transcripts[$0] == nil }
        guard !query.isEmpty, !missing.isEmpty else { return }
        let loaded = await Task.detached(priority: .userInitiated) {
            Dictionary(uniqueKeysWithValues: missing.map { path in
                let url = URL(fileURLWithPath: path).appendingPathComponent("transcript.jsonl")
                return (path, ((try? String(contentsOf: url, encoding: .utf8)) ?? "").lowercased())
            })
        }.value
        transcripts.merge(loaded) { _, new in new }
    }

    private struct Group { var day: Date; var title: String; var items: [SessionSummary] }

    private var filtered: [SessionSummary] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return app.library }
        return app.library.filter { $0.matches(q) || (transcripts[$0.path]?.contains(q) ?? false) }
    }

    private var groups: [Group] {
        let cal = Calendar.current
        let byDay = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.createdAt) }
        return byDay.keys.sorted(by: >).map { day in
            let title: String
            if cal.isDateInToday(day) { title = "Today" }
            else if cal.isDateInYesterday(day) { title = "Yesterday" }
            else { title = day.formatted(.dateTime.weekday(.wide).month().day()) }
            return Group(day: day, title: title, items: byDay[day]!.sorted { $0.createdAt > $1.createdAt })
        }
    }
}

struct ListenButton: View {
    @EnvironmentObject var app: PhoneModel

    var body: some View {
        VStack(spacing: Space.medium) {
            Button { app.startListening() } label: {
                Image(systemName: "waveform")
                    .font(.largeTitle.weight(.semibold)).imageScale(.large)
                    .foregroundStyle(.white)
                    .frame(width: 132, height: 132)
                    .background(Circle().fill(Color.accentColor.gradient))
                    .shadow(color: Color.accentColor.opacity(0.35), radius: 14, y: 6)
            }
            .buttonStyle(.pressable)
            .disabled(app.setupProgress != nil)
            .accessibilityLabel("Listen")
            Text("Listen").font(.title3.weight(.semibold))
            NextLanguagePicker()
            if let p = app.setupProgress {
                VStack(spacing: Space.small) {
                    ProgressView(value: p.fraction)
                    Text("Getting ready: downloading \(p.what). This happens once.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.horizontal, Space.large * 3)
            } else if let e = app.setupError {
                ErrorLabel(text: e).padding(.horizontal, Space.large * 2)
            } else {
                Text(app.hasKey ? "Tap when the conversation starts. Only text is kept, never audio."
                                : "Add your Claude API key in Settings first.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Space.large * 2)
            }
        }
    }
}

/// The language of the next chat. After that chat it is the default from Settings again.
struct NextLanguagePicker: View {
    @EnvironmentObject var app: PhoneModel
    @AppStorage(SessionLanguage.defaultsKey) private var preferred = SessionLanguage.english.id
    /// The languages the recognizer on this iPhone supports.
    @ObservedObject private var choices = LanguageChoices.shared

    var body: some View {
        let current = app.nextLanguage ?? .saved(preferred)
        // A menu with its own label: the system picker's is cut off at the largest text sizes.
        Menu {
            Picker("Language", selection: Binding(get: { current }, set: { app.nextLanguage = $0 })) {
                ForEach(choices.list(with: current)) { Text($0.listName).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: Space.small) {
                Text(current.name)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .frame(minHeight: 44)
        }
        .accessibilityLabel("Language")
        .accessibilityValue(current.listName)
        .disabled(app.setupProgress != nil)
    }
}

struct SessionRow: View {
    var summary: SessionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(summary.displayTitle).font(.body.weight(.medium)).lineLimit(2)
            HStack(spacing: Space.small) {
                Text(summary.createdAt.formatted(date: .omitted, time: .shortened))
                Text("·")
                Text("\(max(1, Int(summary.minutes.rounded()))) min")
                if summary.cards > 0 { Text("·"); Text(summary.cards == 1 ? "1 card" : "\(summary.cards) cards") }
                if let n = summary.notes { Text("·"); Text(n == 1 ? "1 note" : "\(n) notes") }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if !summary.topics.isEmpty {
                Text(summary.topics.prefix(3).joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}
