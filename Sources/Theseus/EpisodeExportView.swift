import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Export Episode: listen back, trim the ends, even out the loudness, cut the false starts Suggest Edits finds, and save
/// one file to upload.
struct EpisodeExportView: View {
    @StateObject private var editor: EpisodeEditor

    init(target: EpisodeTarget) { _editor = StateObject(wrappedValue: EpisodeEditor(target)) }

    var body: some View { EpisodeSheet(editor: editor, player: editor.player) }
}

private struct EpisodeSheet: View {
    @ObservedObject var editor: EpisodeEditor
    @ObservedObject var player: EpisodePlayer
    @Environment(\.dismiss) private var dismiss
    @FocusState private var playFocused: Bool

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
            .frame(maxWidth: .infinity, minHeight: 190)
            .padding(Space.large)
            Divider()
            buttons.padding(Space.large)
        }
        .frame(width: 640)
        .task {
            await editor.load()
            await TestLaunch.runExportSteps(editor)
        }
        .defaultFocus($playFocused, true)
        .onDisappear { editor.close() }
    }

    private func progress(_ text: String, _ done: Double) -> some View {
        ProgressView(value: done) { Text(text) }.frame(maxWidth: 320)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: Space.large) {
            HStack(spacing: Space.medium) {
                Button { editor.togglePlay() } label: {
                    Label(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill")
                        .labelStyle(.iconOnly).frame(width: 20, height: 20)
                }
                .buttonStyle(.bordered).buttonBorderShape(.circle).controlSize(.large)
                .keyboardShortcut(.space, modifiers: [])
                .focused($playFocused)
                .help(player.isPlaying ? "Pause (Space)" : "Play it as it will be saved (Space)")
                .disabled(editor.previewing != nil)
                WaveformTrimmer(editor: editor).frame(height: 72)
            }
            HStack(spacing: Space.large) {
                TrimField(title: "Start", seconds: editor.start, set: editor.setStart)
                TrimField(title: "End", seconds: editor.end, set: editor.setEnd)
                Spacer()
                Text("\(EpisodeEditor.time(editor.position, tenths: false)) · Episode length \(EpisodeEditor.time(editor.episodeLength, tenths: false))")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            Toggle(isOn: $editor.evenLoudness) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Even out loudness")
                    Text("Turns loud moments down and sets the volume podcast apps expect.").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)   // the switch at the right edge, as in Settings
            }
            .toggleStyle(.switch)
            SuggestedEdits(editor: editor, player: player)
            message.frame(minHeight: 20)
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
            Label { Text(problem).lineLimit(2) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                .labelStyle(.symbolAndText)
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
        editor.player.stop()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Audio]
        panel.nameFieldStringValue = SessionFile.fileName(editor.target.title) + ".m4a"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        editor.save(to: url)
    }
}

/// Suggest Edits: a button that looks for false starts, and then the list of them, each to hear and to cut or leave.
private struct SuggestedEdits: View {
    @ObservedObject var editor: EpisodeEditor
    @ObservedObject var player: EpisodePlayer
    /// About four suggestions show at once; more scroll.
    @ScaledMetric private var listHeight: CGFloat = 212

    var body: some View {
        VStack(alignment: .leading, spacing: Space.medium) {
            HStack(spacing: Space.medium) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Suggested edits")
                    status.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                action
            }
            if !editor.suggestions.isEmpty {
                ViewThatFits(in: .vertical) {
                    rows
                    ScrollView { rows }.frame(height: listHeight)
                }
                .frame(maxHeight: listHeight)
                .background(.quinary, in: RoundedRectangle(cornerRadius: Corner.node, style: .continuous))
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch editor.finding {
        case .notAsked:
            Text("Finds where someone breaks off and starts again. Only the transcript is sent to Claude. The audio stays on this Mac.")
        case .listening: Text("Transcribing on this Mac…")
        case .asking: Text("Asking Claude…")
        case .needsKey: Text("Add a Claude API key in Settings (⌘,) to use this.")
        case .failed(let why):
            Label { Text("Couldn’t suggest edits: \(why)").lineLimit(2) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                .labelStyle(.symbolAndText)
        case .found:
            if editor.suggestions.isEmpty {
                Text("No false starts found.")
            } else if editor.accepted.isEmpty {
                Text("\(editor.suggestions.count) found. Nothing is cut until you press Cut.")
            } else {
                Text("\(editor.accepted.count) of \(editor.suggestions.count) cut, \(String(format: "%.1f", editor.removed.reduce(0) { $0 + $1.upperBound - $1.lowerBound })) s in all.")
            }
        }
    }

    @ViewBuilder private var action: some View {
        switch editor.finding {
        case .notAsked, .needsKey: Button("Suggest Edits") { editor.suggestEdits() }
        case .failed: Button("Try Again") { editor.suggestEdits() }
        case .listening(let done): ProgressView(value: done).frame(width: 120).accessibilityLabel("Transcribing")
        case .asking: ProgressView().controlSize(.small).accessibilityLabel("Asking Claude")
        case .found: EmptyView()
        }
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(editor.suggestions.enumerated()), id: \.element.id) { i, s in
                if i > 0 { Divider().padding(.leading, Space.medium) }
                row(s)
            }
        }
    }

    private func row(_ s: EditSuggestion) -> some View {
        let playing = editor.previewing == s.id && player.isPlaying
        let cut = editor.isCut(s)
        return HStack(spacing: Space.medium) {
            Button { editor.togglePreview(s) } label: {
                Label(playing ? "Stop" : "Play the Join", systemImage: playing ? "stop.fill" : "play.fill")
                    .labelStyle(.iconOnly).frame(width: 14, height: 14)
            }
            .buttonStyle(.bordered).buttonBorderShape(.circle)
            .help(playing ? "Stop" : "Hear a few seconds around it with the cut made")
            VStack(alignment: .leading, spacing: 2) {
                Text(s.removed).strikethrough(cut).foregroundStyle(cut ? .secondary : .primary).lineLimit(6).help(s.removed)
                Text("Then: \(s.then)…").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(cut ? "Cut" : "Suggested cut"): \(s.removed). Then: \(s.then)")
            Text("\(EpisodeEditor.time(s.start)) · \(String(format: "%.1f", s.seconds)) s")
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
            Toggle("Cut", isOn: Binding(get: { editor.isCut(s) }, set: { editor.setCut(s, $0) }))
                .toggleStyle(.button)
                .help(cut ? "Put it back" : "Leave this out of the episode")
        }
        .padding(.horizontal, Space.medium)
        .padding(.vertical, Space.small)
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
        .help("Drag the \(title.lowercased()) on the waveform, or step by half a second")
    }
}

/// The whole recording as a waveform. Drag the two ends to trim; click anywhere between them to play from there.
private struct WaveformTrimmer: View {
    @ObservedObject var editor: EpisodeEditor
    @State private var dragging: Edge?
    private enum Edge { case start, end, playhead }
    @ScaledMetric private var handle: CGFloat = 4
    @ScaledMetric private var mark: CGFloat = 3

    var body: some View {
        GeometryReader { g in
            let width = g.size.width
            Canvas { ctx, size in
                let bars = editor.bars
                guard !bars.isEmpty, editor.length > 0 else { return }
                let step = size.width / CGFloat(bars.count)
                let a = x(editor.start, size.width), b = x(editor.end, size.width)
                for (i, v) in bars.enumerated() {
                    let mid = (CGFloat(i) + 0.5) * step
                    let h = max(2, CGFloat(v) * (size.height - Space.medium))
                    let bar = Path(roundedRect: CGRect(x: mid - step * 0.3, y: (size.height - h) / 2, width: step * 0.6, height: h), cornerRadius: step * 0.3)
                    ctx.fill(bar, with: mid >= a && mid <= b ? .color(.accentColor) : .style(.quaternary))
                }
                // Suggested cuts: orange until one is accepted, then grey. Wide enough to see in a long episode.
                for s in editor.suggestions {
                    let from = x(s.start, size.width), to = x(s.end, size.width)
                    let w = max(mark, to - from)
                    let left = min(max(0, (from + to - w) / 2), size.width - w)
                    ctx.fill(Path(roundedRect: CGRect(x: left, y: 0, width: w, height: size.height), cornerRadius: 1),
                             with: .color(editor.isCut(s) ? .gray : .orange))
                }
                for edge in [a, b] {
                    let left = min(max(0, edge - handle / 2), size.width - handle)
                    ctx.fill(Path(roundedRect: CGRect(x: left, y: 0, width: handle, height: size.height), cornerRadius: handle / 2), with: .color(.primary))
                }
                let p = x(editor.position, size.width)
                ctx.fill(Path(CGRect(x: p - 0.5, y: 0, width: 1, height: size.height)), with: .color(.red))
            }
            .background(.quinary, in: RoundedRectangle(cornerRadius: Corner.node, style: .continuous))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if dragging == nil {
                        let at = drag.startLocation.x
                        let toStart = abs(at - x(editor.start, width)), toEnd = abs(at - x(editor.end, width))
                        dragging = min(toStart, toEnd) > 10 ? .playhead : toStart <= toEnd ? .start : .end
                    }
                    let t = Double(drag.location.x / max(width, 1)) * editor.length
                    switch dragging {
                    case .start: editor.setStart(t)
                    case .end: editor.setEnd(t)
                    default: break
                    }
                }
                .onEnded { drag in
                    if dragging == .playhead { editor.seek(Double(drag.location.x / max(width, 1)) * editor.length) }
                    dragging = nil
                })
        }
        .accessibilityElement()
        .accessibilityLabel("Waveform")
        .accessibilityValue("Playing starts at \(EpisodeEditor.time(editor.position))" + (editor.suggestions.isEmpty ? "" : ". \(editor.accepted.count) of \(editor.suggestions.count) suggested cuts made"))
        .accessibilityAdjustableAction { editor.seek(editor.position + ($0 == .increment ? 5 : -5)) }
        .help("Drag the ends to trim. Click to play from there.")
    }

    private func x(_ seconds: Double, _ width: CGFloat) -> CGFloat { editor.length > 0 ? CGFloat(seconds / editor.length) * width : 0 }
}
