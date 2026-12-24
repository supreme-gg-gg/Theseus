import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Export Episode: listen back, trim the ends, even out the loudness, review the false starts Suggest Edits finds
/// before and after, and save one file to upload.
///
/// It is a tool for reviewing, not an editor: every suggestion can be seen and heard with and without its words,
/// and nothing else about the recording can be changed here.
struct EpisodeExportView: View {
    @StateObject private var editor: EpisodeEditor

    init(target: EpisodeTarget) { _editor = StateObject(wrappedValue: EpisodeEditor(target)) }

    var body: some View { EpisodeSheet(editor: editor).presentationSizing(.fitted) }
}

private struct EpisodeSheet: View {
    @ObservedObject var editor: EpisodeEditor
    @Environment(\.dismiss) private var dismiss
    @FocusState private var playFocused: Bool
    @ScaledMetric private var waveHeight: CGFloat = 148

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.small) {
                Text("Export Episode").font(.title2.weight(.semibold))
                Text(editor.target.title).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.large)
            Divider()
            Group {
                switch editor.phase {
                case .preparing(let done): progress("Preparing the recording…", done)
                case .unusable(let why): ContentUnavailableView("Can’t Open the Recording", systemImage: "waveform.slash", description: Text(why))
                default: controls
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(Space.large)
            Divider()
            buttons.padding(Space.large)
        }
        .frame(minWidth: 880, idealWidth: 980, maxWidth: 1600, minHeight: 720, idealHeight: 840, maxHeight: 1400)
        .task {
            await editor.load()
            await TestLaunch.runExportSteps(editor)
        }
        .defaultFocus($playFocused, true)
        // The play button isn't there yet while the recording is prepared.
        .onChange(of: editor.canEdit) { _, ready in if ready { playFocused = true } }
        .onDisappear { editor.close() }
        .sheet(isPresented: Binding(get: { editor.showsChapters }, set: { if !$0 { editor.closeChapters() } })) {
            EpisodeChaptersView(editor: editor)
        }
    }

    private func progress(_ text: String, _ done: Double) -> some View {
        ProgressView(value: done) { Text(text) }.frame(maxWidth: 320)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            PlayerBar(editor: editor, playFocused: $playFocused)
            Waveform(editor: editor).frame(height: waveHeight)
            WaveformKey(editor: editor)
            HStack(spacing: Space.large) {
                TrimField(title: "Start", seconds: editor.start, set: editor.setStart)
                TrimField(title: "End", seconds: editor.end, set: editor.setEnd)
                Spacer()
                Toggle("Even out loudness", isOn: $editor.evenLoudness)
                    .toggleStyle(.switch)
                    .help("Turns loud moments down and sets the volume podcast apps expect")
            }
            Divider()
            SuggestedEdits(editor: editor)
            message.frame(height: 20)
        }
        .disabled(!editor.canEdit)
    }

    /// Progress, the saved file or a problem, always in the same place.
    @ViewBuilder private var message: some View {
        if case .saving(let done) = editor.phase {
            ProgressView(value: done).accessibilityLabel("Exporting")
        } else if case .saved(let url) = editor.phase {
            HStack(spacing: Space.small) {
                Label { Text("Saved “\(url.lastPathComponent)”").lineLimit(1).truncationMode(.middle) } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                .labelStyle(.symbolAndText)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.buttonStyle(.link)
            }
        } else if let problem = editor.problem {
            Label { Text(problem).lineLimit(1) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                .labelStyle(.symbolAndText).help(problem)
        } else {
            Color.clear
        }
    }

    private var buttons: some View {
        HStack {
            Button("Show Original in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting(EpisodeAudio.takes(in: editor.target.dir))
            }
            .help("The untouched recording, to edit in another app such as Audacity")
            Button("Chapters…") { editor.openChapters() }
                .disabled(!editor.canEdit || editor.chapterTopics == nil)
                .help(editor.canEdit && editor.chapterTopics == nil ? "This session’s map has no topics to make chapters from"
                      : "A list of times and titles from the map’s topics, for the episode’s description in podcast apps")
            Spacer()
            if case .saved = editor.phase {
                Button("Export Again…", action: export)
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            } else {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Export…", action: export).keyboardShortcut(.defaultAction).disabled(!editor.canEdit)
            }
        }
    }

    private func export() {
        editor.halt()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Audio]
        panel.nameFieldStringValue = SessionFile.fileName(editor.target.title) + ".m4a"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        editor.save(to: url)
    }
}

// MARK: - The player

/// The play button, the playhead's time, what is playing in words, and the zoom.
private struct PlayerBar: View {
    @ObservedObject var editor: EpisodeEditor
    var playFocused: FocusState<Bool>.Binding
    @ScaledMetric private var playWidth: CGFloat = 104

    var body: some View {
        HStack(spacing: Space.medium) {
            // It shows Pause from the press on, also for the moment before the sound is ready.
            Button { editor.togglePlay() } label: {
                Label(playTitle, systemImage: editor.playing == nil ? "play.fill" : editor.playing == .episode ? "pause.fill" : "stop.fill")
                    .frame(width: playWidth)
            }
            .controlSize(.large)
            .keyboardShortcut(.space, modifiers: [])
            .focused(playFocused)
            .help(editor.playing == nil ? "Play the episode as it will be saved, from the playhead (Space)" : "Stop (Space)")
            ControlGroup {
                Button { editor.nudge(by: -0.1) } label: { Label("Playhead Back", systemImage: "chevron.backward") }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                    .help("Move the playhead back a tenth of a second (←), or a second with Shift")
                Button { editor.nudge(by: 0.1) } label: { Label("Playhead Forward", systemImage: "chevron.forward") }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                    .help("Move the playhead on a tenth of a second (→), or a second with Shift")
            }
            .fixedSize()
            .background {
                // The same with Shift: a second at a time.
                Group {
                    Button("Playhead Back a Second") { editor.nudge(by: -1) }.keyboardShortcut(.leftArrow, modifiers: .shift)
                    Button("Playhead Forward a Second") { editor.nudge(by: 1) }.keyboardShortcut(.rightArrow, modifiers: .shift)
                }
                .opacity(0).accessibilityHidden(true).allowsHitTesting(false)
            }
            Text(EpisodeEditor.time(editor.position)).font(.title3).monospacedDigit()
                .accessibilityLabel("Playhead at \(EpisodeEditor.time(editor.position))")
            VStack(alignment: .leading, spacing: 2) {
                Text(what).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            ControlGroup {
                Button { editor.zoom(by: 0.5) } label: { Label("Zoom Out", systemImage: "minus.magnifyingglass") }
                    .help("Zoom out. You can also pinch or scroll on the waveform.")
                Button { editor.zoom(by: 2) } label: { Label("Zoom In", systemImage: "plus.magnifyingglass") }
                    .help("Zoom in around the playhead. You can also pinch or scroll on the waveform.")
            }
            .fixedSize()
            Button("Whole Episode") { editor.showWholeEpisode() }
                .disabled(!editor.isZoomed)
                .help("Show the whole recording")
        }
    }

    private var playTitle: String {
        switch editor.playing {
        case nil: return "Play Episode"
        case .episode: return "Pause"
        default: return "Stop"
        }
    }

    /// What is playing, or what Play will play.
    private var what: String {
        switch editor.playing {
        case .original(let id): return "Playing suggestion \(number(id)): Original, as recorded"
        case .withCut(let id): return "Playing suggestion \(number(id)): With Cut, its words left out"
        case .episode: return "Playing the episode as it will be saved"
        case nil: return "Plays the episode as it will be saved"
        }
    }

    private var detail: String {
        let cut = editor.accepted.count
        let length = "\(EpisodeEditor.time(editor.episodeLength, tenths: false)) long"
        if cut == 0 { return editor.suggestions.isEmpty ? length : "Nothing is cut · \(length)" }
        return "\(cut) \(cut == 1 ? "section" : "sections") cut and skipped · \(length)"
    }

    private func number(_ id: String) -> Int { (editor.suggestions.firstIndex { $0.id == id } ?? 0) + 1 }
}

/// What the waveform's colours mean, and whether its words can be shown.
private struct WaveformKey: View {
    @ObservedObject var editor: EpisodeEditor

    var body: some View {
        HStack(spacing: Space.large) {
            if !editor.suggestions.isEmpty {
                key("Suggested") { ctx, size in Waveform.band(ctx, CGRect(origin: .zero, size: size), cut: false) }
                key("Cut from the episode") { ctx, size in Waveform.band(ctx, CGRect(origin: .zero, size: size), cut: true) }
            }
            key("Playhead") { ctx, size in ctx.fill(Path(CGRect(x: size.width / 2 - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.red)) }
            key("Start and end") { ctx, size in
                ctx.fill(Path(roundedRect: CGRect(x: size.width / 2 - 2, y: 0, width: 4, height: size.height), cornerRadius: 2), with: .color(.primary))
            }
            Spacer(minLength: 0)
            words
        }
        .font(.caption).foregroundStyle(.secondary)
        .frame(height: 16)
    }

    @ViewBuilder private var words: some View {
        if let done = editor.hearingWords {
            ProgressView(value: done).frame(width: 120).accessibilityLabel("Transcribing")
            Text("Transcribing on this Mac…")
        } else if !editor.words.isEmpty {
            Text(editor.wordsFit ? "Words are heard by machine and can be wrong. Dotted: unsure." : "Zoom in to read the words under the waveform.")
        } else if !editor.suggestions.isEmpty {
            Button("Show Words") { editor.showWords() }
                .buttonStyle(.link)
                .help("Transcribes the recording on this Mac to show its words under the waveform. Nothing is sent anywhere.")
        }
    }

    private func key(_ title: String, _ draw: @escaping (GraphicsContext, CGSize) -> Void) -> some View {
        HStack(spacing: Space.small) {
            Canvas { ctx, size in draw(ctx, size) }.frame(width: 16, height: 11).accessibilityHidden(true)
            Text(title)
        }
    }
}

// MARK: - Suggested edits

/// Suggest Edits: a button that looks for false starts, then the list of them beside the chosen one's before and after.
private struct SuggestedEdits: View {
    @ObservedObject var editor: EpisodeEditor
    @ScaledMetric private var listWidth: CGFloat = 330

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            if editor.suggestions.isEmpty {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Suggested edits").font(.headline)
                    Text("\(count) Choose one to see and hear it before and after, then cut it or leave it in.")
                        .font(.callout).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .top, spacing: Space.medium) {
                    list.frame(width: listWidth)
                    BeforeAndAfter(editor: editor)
                }
                .frame(minHeight: 276, maxHeight: .infinity)
            }
        }
    }

    /// The count, in the words the rows use.
    private var count: String {
        let n = editor.suggestions.count, cut = editor.accepted.count
        let found = "\(n) \(n == 1 ? "suggestion" : "suggestions")"
        if cut == 0 { return "\(found), none cut yet." }
        return "\(found), \(cut) cut from the episode (\(String(format: "%.1f", editor.removedSeconds)) s)."
    }

    /// Before anything is found: what Suggest Edits does, the button, and how it is going.
    @ViewBuilder private var empty: some View {
        switch editor.finding {
        case .listening(let done):
            ProgressView(value: done) { Text("Transcribing on this Mac…") }.frame(maxWidth: 320)
        case .asking:
            ProgressView { Text("Asking Claude…") }
        default:
            ContentUnavailableView {
                Label(title, systemImage: "scissors")
            } description: {
                Text(explanation)
            } actions: {
                if editor.finding != .found {
                    Button(isFailure ? "Try Again" : "Suggest Edits") { editor.suggestEdits() }
                }
            }
        }
    }

    private var isFailure: Bool { if case .failed = editor.finding { return true } else { return false } }

    private var title: String {
        switch editor.finding {
        case .found: return "No False Starts Found"
        case .failed: return "Couldn’t Suggest Edits"
        default: return "Suggested Edits"
        }
    }

    private var explanation: String {
        switch editor.finding {
        case .found: return "Nothing to cut. The episode is ready to export."
        case .failed(let why): return why
        case .needsKey: return "Add a Claude API key in Settings (⌘,) to use this."
        default: return "Finds where someone breaks off and starts again, for you to hear and cut. Only the transcript is sent to Claude. The audio stays on this Mac."
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            List(selection: Binding(get: { editor.focused }, set: { editor.focus($0) })) {
                ForEach(Array(editor.suggestions.enumerated()), id: \.element.id) { i, s in
                    row(i, s)
                }
            }
            .listStyle(.inset)
            .clipShape(RoundedRectangle(cornerRadius: Corner.node, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Corner.node, style: .continuous).strokeBorder(.separator))
            .onChange(of: editor.focused) { _, id in if let id { proxy.scrollTo(id) } }
            .accessibilityLabel("Suggested edits")
        }
    }

    private func row(_ i: Int, _ s: EditSuggestion) -> some View {
        let cut = editor.isCut(s)
        return HStack(alignment: .firstTextBaseline, spacing: Space.small) {
            SuggestionStatus.symbol(cut: cut)
            VStack(alignment: .leading, spacing: 2) {
                Text(Removal.text(editor.talk(around: s), cut: cut, short: true)).lineLimit(2)
                Text("\(i + 1) · \(SuggestionStatus.title(cut: cut)) · \(EpisodeEditor.time(s.range.lowerBound)) · \(String(format: "%.1f", s.range.upperBound - s.range.lowerBound)) s\(s.adjusted == nil ? "" : " · Adjusted")")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        // The list reports a click only when it changes the selection. A click on the row that is already chosen
        // brings the waveform back to it.
        .simultaneousGesture(TapGesture().onEnded { editor.choose(s.id) })
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Suggestion \(i + 1), \(SuggestionStatus.title(cut: cut)). Takes out: \(s.removed)")
    }
}

/// One vocabulary for where a suggestion stands, for the rows, the panel and the waveform.
enum SuggestionStatus {
    static func title(cut: Bool) -> String { cut ? "Cut from the episode" : "Suggested" }

    @ViewBuilder static func symbol(cut: Bool) -> some View {
        Image(systemName: cut ? "scissors.circle.fill" : "circle.dashed")
            .foregroundStyle(cut ? Color.secondary : Color.orange)
            .accessibilityHidden(true)
    }
}

/// A suggestion as a line of talk with the words it takes out struck through.
enum Removal {
    static func text(_ talk: (before: String, removed: String, after: String), cut: Bool, short: Bool) -> AttributedString {
        var before = talk.before, removed = talk.removed
        if short {
            before = before.split(separator: " ").suffix(4).joined(separator: " ")
            let words = removed.split(separator: " ")
            if words.count > 14 { removed = words.prefix(7).joined(separator: " ") + " … " + words.suffix(4).joined(separator: " ") }
        }
        var out = AttributedString(before.isEmpty ? "… " : "…\(before) ")
        var gone = AttributedString(removed.isEmpty ? "less than a word" : removed)
        gone.strikethroughStyle = Text.LineStyle.single
        gone.foregroundColor = Color.secondary
        gone.backgroundColor = (cut ? Color.gray : Color.orange).opacity(0.2)
        out.append(gone)
        out.append(AttributedString(talk.after.isEmpty ? " …" : " \(talk.after)…"))
        return out
    }
}

/// The chosen suggestion before and after: its words in their sentence, three ways to hear it, and Cut.
private struct BeforeAndAfter: View {
    @ObservedObject var editor: EpisodeEditor
    @ScaledMetric private var decideWidth: CGFloat = 64

    var body: some View {
        Group {
            if let s = editor.focusedSuggestion {
                chosen(s)
            } else {
                ContentUnavailableView("No Suggestion Chosen", systemImage: "text.line.first.and.arrowtriangle.forward",
                                       description: Text("Choose a suggestion to see what it takes out, and to hear that place as recorded and with the cut."))
            }
        }
        .padding(Space.medium)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quinary, in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
    }

    private func chosen(_ s: EditSuggestion) -> some View {
        let cut = editor.isCut(s)
        let range = editor.range(of: s)
        let number = (editor.suggestions.firstIndex { $0.id == s.id } ?? 0) + 1
        return VStack(alignment: .leading, spacing: Space.medium) {
            HStack(spacing: Space.medium) {
                Text("Suggestion \(number) of \(editor.suggestions.count)").font(.headline)
                Label { Text(cut ? "Cut from the episode" : "Suggested, still in the episode") } icon: { SuggestionStatus.symbol(cut: cut) }
                    .labelStyle(.symbolAndText)
                Spacer(minLength: 0)
                ControlGroup {
                    Button { editor.focusNext(by: -1) } label: { Label("Previous Suggestion", systemImage: "chevron.up") }
                        .keyboardShortcut(.upArrow, modifiers: [])
                        .help("Previous suggestion (↑)")
                    Button { editor.focusNext(by: 1) } label: { Label("Next Suggestion", systemImage: "chevron.down") }
                        .keyboardShortcut(.downArrow, modifiers: [])
                        .help("Next suggestion (↓)")
                }
                .fixedSize()
            }
            ScrollView {
                Text(Removal.text(editor.talk(around: s), cut: cut, short: false))
                    .font(.title3).lineSpacing(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(minHeight: 44)
            Text("At \(EpisodeEditor.time(range.lowerBound)) · \(cut ? "Removed" : "Would remove") \(String(format: "%.1f", range.upperBound - range.lowerBound)) s\(s.adjusted == nil ? "" : " · Adjusted by you") · The words are heard by machine and can be wrong, so listen.")
                .font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            edges(s)
            HStack(spacing: Space.small) {
                listen(s, .original, "Original", key: "o", help: "Plays this place as recorded, with the struck-through words (O)")
                listen(s, .withCut, "With Cut", key: "w", help: "Plays the same seconds with the struck-through words left out (W)")
                Spacer(minLength: Space.medium)
                Button { editor.setCut(s, !cut) } label: { Text(cut ? "Put Back" : "Cut").frame(minWidth: decideWidth) }
                    .keyboardShortcut("c", modifiers: [])
                    .help(cut ? "Put these words back into the episode (C)" : "Leave these words out of the episode (C)")
            }
            .controlSize(.large)
            HStack(spacing: Space.medium) {
                Text(playing(s)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Picker("Either side", selection: $editor.context) {
                    Text("3 s").tag(3.0)
                    Text("6 s").tag(6.0)
                    Text("10 s").tag(10.0)
                }
                .pickerStyle(.segmented).fixedSize()
                .help("How much talk plays before and after the struck-through words")
            }
        }
    }

    /// Where the cut starts and ends, a word at a time. Dragging an edge on the waveform does the same more freely.
    private func edges(_ s: EditSuggestion) -> some View {
        HStack(spacing: Space.small) {
            Text("Starts")
            ControlGroup {
                Button { editor.stepEdge(.start, by: -1) } label: { Label("Start Earlier", systemImage: "chevron.backward") }
                    .help("Start the cut a word earlier")
                Button { editor.stepEdge(.start, by: 1) } label: { Label("Start Later", systemImage: "chevron.forward") }
                    .help("Start the cut a word later")
            }
            .fixedSize()
            Text("Ends").padding(.leading, Space.small)
            ControlGroup {
                Button { editor.stepEdge(.end, by: -1) } label: { Label("End Earlier", systemImage: "chevron.backward") }
                    .help("End the cut a word earlier")
                Button { editor.stepEdge(.end, by: 1) } label: { Label("End Later", systemImage: "chevron.forward") }
                    .help("End the cut a word later")
            }
            .fixedSize()
            Spacer(minLength: Space.medium)
            Button("Reset to Suggested") { editor.resetEdges() }
                .disabled(s.adjusted == nil)
                .help("Put the edges back where they were suggested")
        }
        .help("Move where the cut starts and ends. You can also drag its edges on the waveform; they settle in the quiet before a word.")
    }

    private func listen(_ s: EditSuggestion, _ what: EpisodeEditor.Listen, _ title: String, key: KeyEquivalent, help: String) -> some View {
        let on = editor.listening == what && editor.playingSuggestion == s.id
        return Button { editor.listen(to: s, what) } label: {
            Label(title, systemImage: on ? "stop.fill" : "play.fill").fixedSize()
        }
        .keyboardShortcut(key, modifiers: [])
        .help(on ? "Stop" : help)
        .accessibilityLabel(on ? "Stop \(title)" : "Play \(title)")
    }

    /// Which version is playing now, always on the same line.
    private func playing(_ s: EditSuggestion) -> String {
        guard editor.playingSuggestion == s.id else { return "Original has the words. With Cut leaves them out." }
        switch editor.playing {
        case .original: return "Playing Original: as recorded"
        default: return "Playing With Cut: the words left out"
        }
    }
}

/// "Start 0:12.5" with arrows, for the last half second a drag on the waveform is too coarse for.
private struct TrimField: View {
    let title: String
    let seconds: Double
    let set: (Double) -> Void

    var body: some View {
        Stepper {
            HStack(spacing: Space.small) {
                Text(title)
                Text(EpisodeEditor.time(seconds)).monospacedDigit().foregroundStyle(.secondary)
            }
        } onIncrement: { set(seconds + 0.5) } onDecrement: { set(seconds - 0.5) }
        .accessibilityValue(EpisodeEditor.time(seconds))
        .help("Where the episode \(title == "Start" ? "starts" : "ends"). Drag the dark bar on the waveform, or step by half a second.")
    }
}

// MARK: - The waveform

/// The recording as a waveform that zooms: a time ruler, the level, every suggestion as a shaded stretch, the words
/// under it when close in, the trimmed ends and the playhead. Click to put the playhead down, drag the dark bars to
/// trim, pinch or scroll to zoom and move.
private struct Waveform: View {
    @ObservedObject var editor: EpisodeEditor
    @State private var dragging: Grab?
    @State private var pinched: Double?
    @StateObject private var pointer = Pointer()
    private enum Grab { case start, end, cutStart, cutEnd, playhead }
    @ScaledMetric private var handle: CGFloat = 4
    @ScaledMetric private var grip: CGFloat = 22
    @ScaledMetric private var mark: CGFloat = 3
    @ScaledMetric private var ruler: CGFloat = 16
    @ScaledMetric private var wordRow: CGFloat = 15

    /// Where the pointer is over the waveform, for the scroll wheel.
    final class Pointer: ObservableObject {
        var x: CGFloat?
        var width: CGFloat = 1
        var monitor: Any?
        var overEdge = false
    }

    /// What a press at `at` takes hold of: an end of the episode, or an edge of the chosen suggestion when it is
    /// wide enough on screen to have two.
    private func grab(at: CGFloat, _ width: CGFloat) -> Grab? {
        var near: [(Grab, CGFloat)] = [(.start, abs(at - x(editor.start, width))), (.end, abs(at - x(editor.end, width)))]
        if let s = editor.focusedSuggestion, x(s.range.upperBound, width) - x(s.range.lowerBound, width) >= mark * 4 {
            // An edge of the cut wins over an end of the episode that happens to be at the same place.
            near.insert((.cutStart, abs(at - x(s.range.lowerBound, width)) - 1), at: 0)
            near.insert((.cutEnd, abs(at - x(s.range.upperBound, width)) - 1), at: 1)
        }
        return near.filter { $0.1 <= 7 }.min { $0.1 < $1.1 }?.0
    }

    var body: some View {
        GeometryReader { g in
            let width = g.size.width
            Canvas { ctx, size in draw(ctx, size) }
                .background(.quinary, in: RoundedRectangle(cornerRadius: Corner.node, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: Corner.node, style: .continuous))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if dragging == nil { dragging = grab(at: drag.startLocation.x, width) ?? .playhead }
                        let to = time(drag.location.x, width)
                        // An edge settles on the quiet before a word when it comes within a few points of one.
                        let snap = Double(8 / max(width, 1)) * (editor.visible.upperBound - editor.visible.lowerBound)
                        switch dragging {
                        case .start: editor.setStart(to)
                        case .end: editor.setEnd(to)
                        case .cutStart: editor.moveEdge(.start, to: to, snap: snap)
                        case .cutEnd: editor.moveEdge(.end, to: to, snap: snap)
                        default: break
                        }
                    }
                    .onEnded { drag in
                        switch dragging {
                        case .playhead: editor.seek(time(drag.location.x, width))
                        case .cutStart, .cutEnd: editor.edgesMoved()
                        default: break
                        }
                        dragging = nil
                    })
                .simultaneousGesture(MagnifyGesture()
                    .onChanged { pinch in
                        let span = editor.visible.upperBound - editor.visible.lowerBound
                        let began = pinched ?? span
                        pinched = began
                        editor.zoom(by: span / max(0.01, began / pinch.magnification), around: time(pinch.startLocation.x, width))
                    }
                    .onEnded { _ in pinched = nil })
                .onContinuousHover { phase in
                    pointer.width = width
                    if case .active(let at) = phase { pointer.x = at.x } else { pointer.x = nil }
                    // The pointer shows what can be dragged sideways.
                    let over = pointer.x.flatMap { grab(at: $0, width) } != nil
                    if over != pointer.overEdge {
                        pointer.overEdge = over
                        if over { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                }
        }
        .onAppear(perform: watchScrolling)
        .onDisappear {
            if let monitor = pointer.monitor { NSEvent.removeMonitor(monitor) }
            pointer.monitor = nil
            if pointer.overEdge { NSCursor.pop() }
            pointer.overEdge = false
        }
        .accessibilityElement()
        .accessibilityLabel("Waveform")
        .accessibilityValue("Playhead at \(EpisodeEditor.time(editor.position)). Showing \(EpisodeEditor.time(editor.visible.lowerBound, tenths: false)) to \(EpisodeEditor.time(editor.visible.upperBound, tenths: false)).")
        .accessibilityAdjustableAction { editor.nudge(by: $0 == .increment ? 1 : -1) }
        .help("Click to put the playhead there, then Space to play. Drag the dark bars to trim, or the edges of the chosen suggestion to move them. Pinch or scroll to zoom and move.")
    }

    /// A scroll over the waveform: sideways moves along the recording, up and down zooms around the pointer.
    private func watchScrolling() {
        guard pointer.monitor == nil else { return }
        let pointer = pointer, editor = editor
        pointer.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard let at = pointer.x else { return event }
            let span = editor.visible.upperBound - editor.visible.lowerBound
            let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
            let fine: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 8
            if abs(dx) > abs(dy) {
                editor.scroll(by: -Double(dx * fine / max(pointer.width, 1)) * span)
            } else if dy != 0 {
                editor.zoom(by: exp(Double(dy * fine) * 0.01), around: editor.visible.lowerBound + Double(at / max(pointer.width, 1)) * span)
            }
            return nil
        }
    }

    private func x(_ seconds: Double, _ width: CGFloat) -> CGFloat {
        let span = editor.visible.upperBound - editor.visible.lowerBound
        return span > 0 ? CGFloat((seconds - editor.visible.lowerBound) / span) * width : 0
    }

    private func time(_ x: CGFloat, _ width: CGFloat) -> Double {
        editor.visible.lowerBound + Double(x / max(width, 1)) * (editor.visible.upperBound - editor.visible.lowerBound)
    }

    // MARK: Drawing

    private func draw(_ ctx: GraphicsContext, _ size: CGSize) {
        let span = editor.visible.upperBound - editor.visible.lowerBound
        guard span > 0, editor.length > 0 else { return }
        // The words get two rows under the level when they have room; otherwise the level has it all.
        let words = editor.wordsFit && !editor.words.isEmpty ? wordRow * 2 + Space.small : 0
        let wave = CGRect(x: 0, y: ruler, width: size.width, height: max(10, size.height - ruler - words))
        func at(_ t: Double) -> CGFloat { x(t, size.width) }

        drawRuler(ctx, size, span)
        // The level. Bars drawn for an earlier view stay at their place in time until the new ones arrive.
        let bars = editor.bars, drawn = editor.barsWindow
        let cut = editor.removed
        if !bars.isEmpty, drawn.upperBound > drawn.lowerBound {
            let each = (drawn.upperBound - drawn.lowerBound) / Double(bars.count)
            let step = CGFloat(each / span) * size.width
            for (i, v) in bars.enumerated() {
                let t = drawn.lowerBound + (Double(i) + 0.5) * each
                let mid = at(t)
                guard mid > -step, mid < size.width + step else { continue }
                let h = max(2, CGFloat(v) * (wave.height - Space.medium))
                let bar = Path(roundedRect: CGRect(x: mid - step * 0.3, y: wave.midY - h / 2, width: step * 0.6, height: h), cornerRadius: min(step * 0.3, 2))
                let kept = t >= editor.start && t <= editor.end && !cut.contains { $0.lowerBound <= t && t <= $0.upperBound }
                ctx.fill(bar, with: kept ? .color(.accentColor) : .style(.quaternary))
            }
        }
        // Every suggestion as a stretch: orange while it is only suggested, grey and hatched once it is cut.
        for s in editor.suggestions {
            let r = editor.range(of: s)
            guard r.upperBound >= editor.visible.lowerBound, r.lowerBound <= editor.visible.upperBound else { continue }
            let from = at(r.lowerBound), to = at(r.upperBound)
            let isCut = editor.isCut(s), focused = s.id == editor.focused
            if to - from < mark * 2 {
                // Too narrow to shade: a mark wide enough to see in a long episode.
                let left = min(max(0, (from + to - mark) / 2), size.width - mark)
                ctx.fill(Path(roundedRect: CGRect(x: left, y: wave.minY, width: mark, height: wave.height), cornerRadius: 1),
                         with: .color(isCut ? .gray : .orange))
            } else {
                let rect = CGRect(x: from, y: wave.minY, width: to - from, height: wave.height)
                Self.band(ctx, rect, cut: isCut, strong: focused)
                if focused, to - from >= mark * 4 {
                    // Its edges can be dragged: a grip on each says so.
                    for x in [from, to] {
                        let pill = CGRect(x: x - 3, y: wave.midY - grip / 2, width: 6, height: grip)
                        ctx.fill(Path(roundedRect: pill, cornerRadius: 3), with: .color(isCut ? .gray : .orange))
                        ctx.stroke(Path(roundedRect: pill, cornerRadius: 3), with: .color(Color(nsColor: .windowBackgroundColor)), lineWidth: 1)
                    }
                }
            }
            if focused, to - from >= mark * 2 {
                let label = ctx.resolve(Text("\(isCut ? "Cut" : "Suggested") · \(String(format: "%.1f", r.upperBound - r.lowerBound)) s\(s.adjusted == nil ? "" : " · Adjusted")").font(.caption.weight(.medium)).foregroundStyle(.primary))
                let box = label.measure(in: size)
                let centre = min(max(box.width / 2 + Space.small, (from + to) / 2), size.width - box.width / 2 - Space.small)
                let plate = CGRect(x: centre - box.width / 2 - 5, y: wave.minY + 3, width: box.width + 10, height: box.height + 4)
                ctx.fill(Path(roundedRect: plate, cornerRadius: plate.height / 2), with: .color(Color(nsColor: .windowBackgroundColor).opacity(0.9)))
                ctx.draw(label, at: CGPoint(x: plate.midX, y: plate.midY), anchor: .center)
            }
        }
        for edge in [editor.start, editor.end] where editor.visible.contains(edge) {
            let left = min(max(0, at(edge) - handle / 2), size.width - handle)
            ctx.fill(Path(roundedRect: CGRect(x: left, y: wave.minY, width: handle, height: wave.height), cornerRadius: handle / 2), with: .color(.primary))
        }
        drawWords(ctx, size, top: wave.maxY + Space.small / 2)
        let p = at(editor.position)
        if p >= -1, p <= size.width + 1 {
            ctx.fill(Path(CGRect(x: p - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.red))
            var head = Path()
            head.move(to: CGPoint(x: p - 5, y: 0)); head.addLine(to: CGPoint(x: p + 5, y: 0)); head.addLine(to: CGPoint(x: p, y: 7)); head.closeSubpath()
            ctx.fill(head, with: .color(.red))
        }
    }

    /// A stretch that a suggestion takes out: a wash of colour between two edges, and hatched once it is cut, so that
    /// the two are told apart by more than colour.
    static func band(_ ctx: GraphicsContext, _ rect: CGRect, cut: Bool, strong: Bool = false) {
        let color: Color = cut ? .gray : .orange
        ctx.fill(Path(rect), with: .color(color.opacity(cut ? 0.3 : 0.22)))
        if cut {
            var hatch = Path()
            var x = rect.minX - rect.height
            while x < rect.maxX {
                hatch.move(to: CGPoint(x: x, y: rect.maxY)); hatch.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
                x += 6
            }
            var inside = ctx
            inside.clip(to: Path(rect))
            inside.stroke(hatch, with: .color(color.opacity(0.7)), lineWidth: 1)
        }
        let edge: CGFloat = strong ? 2 : 1
        for x in [rect.minX, rect.maxX - edge] {
            ctx.fill(Path(CGRect(x: x, y: rect.minY, width: edge, height: rect.height)), with: .color(color))
        }
    }

    /// Times along the top, at a step that leaves the labels room.
    private func drawRuler(_ ctx: GraphicsContext, _ size: CGSize, _ span: Double) {
        let steps: [Double] = [0.1, 0.2, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600]
        let perPoint = span / Double(max(size.width, 1))
        let step = steps.first { $0 / perPoint >= 84 } ?? 3600
        var t = (editor.visible.lowerBound / step).rounded(.up) * step
        while t <= editor.visible.upperBound {
            let at = x(t, size.width)
            ctx.fill(Path(CGRect(x: at, y: ruler - 5, width: 1, height: 5)), with: .style(.tertiary))
            let label = ctx.resolve(Text(EpisodeEditor.time(t, tenths: step < 1)).font(.caption2).monospacedDigit().foregroundStyle(.secondary))
            if at + 4 + label.measure(in: size).width < size.width { ctx.draw(label, at: CGPoint(x: at + 4, y: ruler / 2), anchor: .leading) }
            t += step
        }
    }

    /// The transcribed words at their times, in two rows so that neighbours have room. The ones a suggestion takes
    /// out are struck through; a dotted line marks a word the recognizer was unsure of.
    private func drawWords(_ ctx: GraphicsContext, _ size: CGSize, top: CGFloat) {
        let all = editor.words
        guard editor.wordsFit, !all.isEmpty else { return }
        let first = all.partitioningIndex { $0.end >= editor.visible.lowerBound }
        var free: [CGFloat] = [-.infinity, -.infinity]   // where each row's last word ends
        let starts = editor.wordStarts
        for i in first..<all.count {
            let w = all[i]
            if w.start > editor.visible.upperBound { break }
            let middle = i < starts.count ? editor.middle(ofWord: i) : (w.start + w.end) / 2
            let gone = editor.suggestions.contains { editor.range(of: $0).contains(middle) }
            var text = Text(w.text).font(.caption).foregroundStyle(gone ? .secondary : .primary)
            if gone { text = text.strikethrough() }
            if let sure = w.confidence, sure < EpisodeEditor.unsure { text = text.underline(pattern: .dot) }
            let label = ctx.resolve(text)
            let from = x(i < starts.count ? starts[i] : w.start, size.width), width = label.measure(in: size).width
            ctx.fill(Path(CGRect(x: from, y: top - 3, width: 1, height: 3)), with: .style(.tertiary))
            guard let row = free.indices.first(where: { free[$0] + 4 <= from }) else { continue }
            free[row] = from + width
            ctx.draw(label, at: CGPoint(x: from, y: top + CGFloat(row) * wordRow), anchor: .topLeading)
        }
    }
}
