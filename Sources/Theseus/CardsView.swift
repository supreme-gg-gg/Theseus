import AppKit
import SwiftUI

/// Research cards, built to be read in two seconds: the headline and the verdict.
/// Click a card for the detail, what it was about, and the sources.
/// At most `maxVisibleCards` on screen, pinned first, then newest. Unprompted cards fade after
/// `proactiveCardLifetime` seconds (180 by default) unless pinned or among the two newest; answers to direct questions stay until dismissed.
/// Reasoning notes share the column (at most `maxVisibleNotes`, so they never crowd out the evidence).
struct CardsColumn: View {
    @ObservedObject var session: Session
    let transcriber: Transcriber
    @EnvironmentObject private var app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("maxVisibleCards") private var maxVisible = 4
    /// Claims whose card from an earlier session is shown.
    @State private var openedClaims: Set<String> = []
    @State private var showHistory = false

    private static let maxVisibleNotes = 2

    private var visible: [StackItem] {
        let cards = session.cards.filter { !$0.dismissed }
            .sorted { a, b in a.pinned != b.pinned ? a.pinned : a.createdAt > b.createdAt }
            .prefix(maxVisible)
        let notes = session.notes.filter { !$0.dismissed && (!$0.faded || session.isReview) }.suffix(Self.maxVisibleNotes)
        return StackItem.merged(Array(cards), Array(notes))
    }

    var body: some View {
        ScrollViewReader { scroll in
            VStack(alignment: .leading, spacing: 0) {
                PanelHeader {
                    Text("Cards")
                    CardFrequencyPicker(session: session)
                        .labelsHidden()
                        .buttonStyle(.borderless)
                        .fixedSize()
                } controls: {
                    ClaimCountButton(session: session, scroll: scroll)
                    if !session.cards.isEmpty || !session.notes.isEmpty {
                        Button { showHistory.toggle() } label: {
                            Label("All Cards", systemImage: "clock.arrow.circlepath").labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderless)
                        .help("All cards and notes (\(session.cards.count + session.notes.count))")
                        .popover(isPresented: $showHistory, arrowEdge: .bottom) {
                            CardHistory(session: session).environment(\.sessionLanguage, session.language)
                        }
                    }
                }
                ScrollView {
                    VStack(spacing: Space.medium) {
                        ForEach(session.pendingQuestions, id: \.self) { q in PendingCard(title: session.language[.answering], text: q) }
                        if let claim = session.checkingClaim { PendingCard(title: session.language[.researching], text: claim) }
                        ForEach(visible) { item in
                            Group {
                                switch item {
                                case .card(let card): CardView(card: card, session: session)
                                case .note(let note):
                                    ReasoningNoteView(note: note, name: session.shownName) { session.dismissNote(note.id) }
                                }
                            }
                                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                        }
                        if visible.isEmpty && session.pendingQuestions.isEmpty && session.checkingClaim == nil && session.claims.isEmpty {
                            VStack(alignment: .leading, spacing: Space.small) {
                                EmptyCardsHint(imported: session.meta.importedFrom != nil, wakePhrase: session.language.wakePhrase)
                                if session.canChangeLanguage {
                                    LanguagePicker(session: session, listening: app.isListening).padding(.horizontal, Space.small)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ClaimList(session: session, opened: $openedClaims) { e in
                            EarlierCard(check: e, project: session.meta.project)
                        }
                        .disabled(app.importingOpenSession)
                        .onReceive(app.tourStep) { s in
                            if s.name == "claim", let c = session.claims.filter({ $0.earlier != nil }).reversed().dropFirst(s.n).first { openedClaims.formSymmetricDifference([c.id]) }
                        }
                    }
                    .padding(Space.medium)
                    .animation(.unlessReduced(reduceMotion, .spring(duration: 0.35)), value: visible.map(\.id))
                }
                .environment(\.sessionLanguage, session.language)   // the cards, notes and claims; the header and Ask stay in English
                Divider()
                AskRow(session: session, transcriber: transcriber)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// The card an earlier session has on a claim. Its file is read once: the column is drawn again with every line that is said.
private struct EarlierCard: View {
    @EnvironmentObject private var app: AppModel
    let check: EarlierCheck
    let project: String?
    @State private var card: Card?

    var body: some View {
        VStack(spacing: 0) {
            if let card { CardView(card: card, session: nil, startExpanded: true, inline: true) }
        }
        .task(id: check) { card = app.card(of: check, in: project) }
    }
}

/// How much is checked without being asked: in the Cards header and the Session menu.
struct CardFrequencyPicker: View {
    @ObservedObject var session: Session
    var body: some View {
        Picker("Card Frequency", selection: Binding(get: { session.meta.proactivity }, set: { session.setProactivity($0) })) {
            ForEach(Proactivity.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        .help("How much Theseus checks on its own. Quiet lists claims for you to check. Balanced checks up to 18 an hour and lists the rest. Eager checks nearly everything and points out gaps in reasoning. Direct questions always work.")
    }
}

/// The language this session is held in: under the hint of a session that hasn't started, and in the Session menu.
/// It can't be changed once something was said or while listening. It leaves the language of new sessions (Settings) alone.
struct LanguagePicker: View {
    @ObservedObject var session: Session
    var listening: Bool
    /// The languages the recognizer on this Mac supports.
    @ObservedObject private var choices = LanguageChoices.shared

    var body: some View {
        Picker("Language", selection: Binding(get: { session.language }, set: { session.setLanguage($0) })) {
            ForEach(choices.list(with: session.language)) { Text($0.listName).tag($0) }
        }
        .pickerStyle(.menu)
        .disabled(!session.canChangeLanguage || listening)
        .help("The language this session is spoken in. Theseus transcribes it and writes its cards and map in it. It is chosen before the session starts. New sessions start in the one chosen in Settings.")
    }
}

/// Under the cards: what Theseus is doing, and the field to ask it something (⌘K). Both always have their place,
/// so nothing moves when the state changes.
struct AskRow: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var session: Session
    @ObservedObject var transcriber: Transcriber
    @State private var question = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            HStack(spacing: Space.small) {
                if session.askHeld {
                    // What's being heard, so you can see the question before you let go.
                    Label {
                        HeardSoFar(pending: transcriber.pending)
                            .lineLimit(1)
                            .truncationMode(.head)
                    } icon: { Image(systemName: "waveform").foregroundStyle(.tint) }
                        .labelStyle(.symbolAndText)
                        .font(.subheadline.weight(.semibold))
                } else if app.importingOpenSession {
                    ImportingLine(queue: app.imports)
                } else if session.askArmedUntil != nil {
                    Label { Text("Listening for your question…") } icon: { Image(systemName: "ear").foregroundStyle(.tint) }
                        .labelStyle(.symbolAndText)
                        .font(.subheadline.weight(.semibold))
                } else if let hint = app.askHint {
                    Label { Text(hint).lineLimit(1) } icon: { Image(systemName: "info.circle").foregroundStyle(.secondary) }
                        .labelStyle(.symbolAndText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    StatusIndicator(session: session, transcriber: transcriber, recorder: app.recorder)
                }
                Spacer(minLength: Space.medium)
                MicLevelMeter(meter: transcriber.meter).frame(width: 36, height: 4)
                    .opacity(app.isListening ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .frame(height: 16)
            TextField("Ask Theseus", text: $question)
                .textFieldStyle(.roundedBorder)
                .controlSize(.large)
                .focused($focused)
                .disabled(app.importingOpenSession)
                .help("Type a question (⌘K), or hold ⌃⌥Space while you say it")
                .onSubmit {
                    let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !q.isEmpty else { return }
                    session.addUtterance(q, source: .typed, forceAsk: true)
                    question = ""
                }
        }
        .padding(Space.medium)
        .onChange(of: app.focusAskRequest) { focused = true }
    }
}

/// The question as far as it has been heard, while Ask is held. A view of its own, so the words arriving redraw only this.
private struct HeardSoFar: View {
    @ObservedObject var pending: PendingWords
    var body: some View { Text(pending.text.isEmpty ? "Listening… let go to ask" : pending.text) }
}

/// The meter, following the microphone by itself: its six changes a second redraw nothing else.
private struct MicLevelMeter: View {
    @ObservedObject var meter: MicLevel
    var body: some View { LevelMeter(level: meter.value) }
}

struct CardView: View {
    let card: Card
    /// To pin and hide the card; nil for an answer on a project's page.
    let session: Session?
    var startExpanded = false
    /// Shown inside another panel (map inspector, history): no pin or dismiss.
    var inline = false
    /// Takes the card away for good (a project's page).
    var remove: (() -> Void)? = nil
    @State private var showSources: Bool?
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sessionLanguage) private var language

    private var sourcesOpen: Bool { showSources ?? startExpanded }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            // Kind and verdict, like a mail header line.
            HStack(spacing: Space.medium) {
                CardKicker(card: card)
                Spacer(minLength: 0)
                if !inline {
                    // Always there, so hovering doesn't shift the line; also in the context menu.
                    Button { session?.setPinned(card.id, !card.pinned) } label: {
                        Label(card.pinned ? "Unpin" : "Pin", systemImage: card.pinned ? "pin.fill" : "pin").labelStyle(.iconOnly)
                    }
                    .help(card.pinned ? "Unpin" : "Pin: keep on screen")
                    .opacity(hovering || card.pinned ? 1 : 0)
                    Button { session?.dismiss(card.id) } label: { Label("Hide", systemImage: "eye.slash").labelStyle(.iconOnly) }
                        .help("Hide (it stays under All Cards)")
                        .opacity(hovering ? 1 : 0)
                }
                if let remove {
                    Button(action: remove) { Label("Remove…", systemImage: "trash").labelStyle(.iconOnly) }
                        .help("Remove this answer")
                        .opacity(hovering ? 1 : 0)
                }
            }
            .buttonStyle(.borderless)

            if let q = card.question, card.origin == .direct {
                Text(language.quoted(q)).font(.callout).foregroundStyle(.secondary).lineLimit(3)
            }
            Text(language.shown(card.headline))
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            if !card.detail.isEmpty {
                Text(language.shown(card.detail))
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TrustLabel(card: card)
            if let moments = card.moments, !moments.isEmpty { MomentButtons(moments: moments) }
            HStack(alignment: .firstTextBaseline, spacing: Space.small) {
                if let about = card.reLine(in: language) {
                    Text(about).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                if !card.sources.isEmpty {
                    Button {
                        withAnimation(.unlessReduced(reduceMotion, .easeInOut(duration: 0.18))) { showSources = !sourcesOpen }
                    } label: {
                        Label(language.count(card.sources.count, .source, .sources),
                              systemImage: sourcesOpen ? "chevron.down" : "chevron.right")
                            .labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .fixedSize()
                }
            }
            if sourcesOpen {
                VStack(alignment: .leading, spacing: Space.small) {
                    ForEach(card.sources, id: \.url) { s in
                        HStack(spacing: Space.small) {
                            Image(systemName: "link").foregroundStyle(.tertiary)
                            if let url = URL(string: s.url) {
                                Link(s.title, destination: url).lineLimit(1).truncationMode(.tail).multilineTextAlignment(.leading)
                            } else {
                                Text(s.title).lineLimit(1)
                            }
                            Text(hostName(s.url)).foregroundStyle(.tertiary).lineLimit(1)
                        }
                        .font(.caption)
                        .help(s.url)
                    }
                }
                .padding(.top, 2)
            }
        }
        .cardFrame(card)
        .contextMenu {
            if !inline {
                Button(card.pinned ? "Unpin" : "Pin") { session?.setPinned(card.id, !card.pinned) }
                Button("Hide") { session?.dismiss(card.id) }
                Divider()
            }
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(card.plainText(in: language), forType: .string)
            }
            if let remove {
                Divider()
                Button("Remove…", role: .destructive, action: remove)
            }
        }
        .onHover { hovering = $0 }
    }
}

private extension Card {
    /// What Copy puts on the clipboard.
    func plainText(in l: SessionLanguage) -> String {
        ([kicker(in: l), l.shown(headline), l.shown(detail)] + (moments ?? []).map { "\($0.label(in: l)): \(l.quoted($0.quote))" } + sources.map { "\($0.title): \($0.url)" }).filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

struct EmptyCardsHint: View {
    var imported = false
    /// "Hey Theseus" is heard in this session's language (English only).
    var wakePhrase = true
    var body: some View {
        VStack(alignment: .leading, spacing: Space.small) {
            Text("No cards yet").font(.headline)
            Text(imported ? "Theseus looks nothing up while it imports a recording. Claims worth checking are listed here, and you choose which to check." :
                 "Theseus checks claims and numbers as you talk. To ask directly, hold ⌃⌥Space while you speak\(wakePhrase ? ", say “Hey Theseus, …”," : "") or type below.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(Space.small)
    }
}

struct CardHistory: View {
    @ObservedObject var session: Session
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.medium) {
                ForEach(StackItem.merged(session.cards, session.notes)) { item in
                    HStack(alignment: .top) {
                        switch item {
                        case .card(let card):
                            CardView(card: card, session: session, inline: true)
                            if card.dismissed {
                                Button("Show") { session.restore(card.id) }.controlSize(.small)
                            }
                        case .note(let note):
                            ReasoningNoteView(note: note, name: session.shownName,
                                              dismiss: note.dismissed ? nil : { session.dismissNote(note.id) })
                            if note.dismissed {
                                Button("Show") { session.restoreNote(note.id) }.controlSize(.small)
                            }
                        }
                    }
                }
            }
            .padding(Space.medium)
        }
        .frame(width: 420, height: 520)
    }
}
