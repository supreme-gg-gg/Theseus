import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Chapters…: the times and titles to paste into the episode's description, to look over first. The titles come from
/// the map, and the map can have misheard a name.
struct EpisodeChaptersView: View {
    @ObservedObject var editor: EpisodeEditor
    /// What Copy or Save last did, until the list changes.
    @State private var done: Done?
    @ScaledMetric private var timeWidth: CGFloat = 64

    private enum Done: Equatable { case copied, saved(URL), failed(String) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.small) {
                Text("Chapters").font(.title2.weight(.semibold))
                Text("Made from the map’s topics, for the episode’s description in Apple Podcasts or Spotify. Check the titles first: the map can mishear names.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.large)
            Divider()
            VStack(spacing: Space.medium) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: Space.medium) {
                    message
                    Spacer(minLength: 0)
                    Button("Reset to Suggested") { editor.resetChapters() }
                        .disabled(!editor.chaptersAreChanged)
                        .help("Put back every chapter and title as they were made from the map")
                }
            }
            .padding(Space.large)
            Divider()
            buttons.padding(Space.large)
        }
        .frame(width: 580, height: 520)
        // Suggest Edits was transcribing when this opened, and is done or has stopped.
        .onChange(of: editor.finding.isBusy) { _, busy in if !busy { editor.makeChapters() } }
        .onChange(of: list) { done = nil }
    }

    private var list: [Chapter] { editor.chapters ?? [] }

    @ViewBuilder private var content: some View {
        if editor.chapters != nil {
            if list.isEmpty {
                ContentUnavailableView("No Chapters", systemImage: "list.bullet",
                                       description: Text("What is on the map wasn’t found in this recording."))
            } else {
                rows
            }
        } else if editor.finding == .asking {
            ProgressView { Text("Waiting for Suggest Edits…") }
        } else if let heard = hearing {
            ProgressView(value: heard) { Text("Transcribing on this Mac…") }.frame(maxWidth: 320)
        } else if editor.heardNothing {
            ContentUnavailableView {
                Label("Couldn’t Make Chapters", systemImage: "list.bullet")
            } description: {
                Text("The recording couldn’t be transcribed on this Mac.")
            } actions: {
                Button("Try Again") { editor.makeChapters() }
            }
        } else {
            ProgressView()
        }
    }

    private var hearing: Double? {
        if case .listening(let done) = editor.finding { return done }
        return editor.hearingWords
    }

    private var rows: some View {
        List {
            ForEach(list) { chapter in
                HStack(spacing: Space.medium) {
                    Text(ChapterList.stamp(chapter.seconds)).monospacedDigit().foregroundStyle(.secondary)
                        .frame(width: timeWidth, alignment: .leading)
                    ChapterTitleField(chapter: chapter) { editor.setChapterTitle(chapter.id, $0) }
                    Button { editor.removeChapter(chapter.id) } label: {
                        Label("Remove Chapter", systemImage: "minus.circle").labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .disabled(list.count == 1)
                    .help(chapter.id == list.first?.id ? "Remove this chapter. The next one starts the episode." : "Remove this chapter. Its talk joins the one before.")
                }
                .padding(.vertical, 2)
            }
        }
        .listStyle(.inset)
        .clipShape(RoundedRectangle(cornerRadius: Corner.node, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Corner.node, style: .continuous).strokeBorder(.separator))
        .accessibilityLabel("Chapters")
    }

    /// What Copy or Save did, or what is missing, always in the same place.
    @ViewBuilder private var message: some View {
        switch done {
        case .copied:
            note("Copied. Paste it into the episode’s description.", "checkmark.circle.fill", .green)
        case .saved(let url):
            HStack(spacing: Space.small) {
                note("Saved “\(url.lastPathComponent)”", "checkmark.circle.fill", .green)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }.buttonStyle(.link).fixedSize()
            }
        case .failed(let why):
            note(why, "exclamationmark.triangle.fill", .red)
        case nil:
            if editor.chapters != nil, list.count < ChapterList.fewest {
                note("Apple Podcasts and Spotify need at least three chapters.", "exclamationmark.triangle.fill", .orange)
            }
        }
    }

    private func note(_ text: String, _ symbol: String, _ color: Color) -> some View {
        Label { Text(text).lineLimit(1).truncationMode(.middle) } icon: { Image(systemName: symbol).foregroundStyle(color) }
            .labelStyle(.symbolAndText).help(text)
    }

    private var buttons: some View {
        HStack {
            Button("Copy") {
                editor.copyChapters()
                done = .copied
            }
            .disabled(list.isEmpty)
            .help("Copy the times and titles, one chapter a line")
            Button("Save…", action: save)
                .disabled(list.isEmpty)
                .help("Save the times and titles as a text file")
            Spacer()
            Button("Cancel") { editor.closeChapters(keeping: false) }.keyboardShortcut(.cancelAction)
                .help("Close, with the titles and chapters as they were")
            Button("Done") { editor.closeChapters() }.keyboardShortcut(.defaultAction)
        }
    }

    private func save() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = SessionFile.fileName(editor.target.title) + " chapters.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try editor.saveChapters(to: url)
            done = .saved(url)
        } catch { done = .failed("Couldn’t save the chapters: \(error.localizedDescription)") }
    }
}

/// A title being typed is kept as it is typed; what goes into the list is on one line, and an empty one is the
/// suggested title again.
private struct ChapterTitleField: View {
    let chapter: Chapter
    let set: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Title", text: $text)
            .textFieldStyle(.roundedBorder).labelsHidden()
            .focused($focused)
            .onAppear { text = chapter.title }
            .onChange(of: text) { _, new in
                let title = ChapterTitle.line(new)
                if title != chapter.title { set(title) }
            }
            // Reset, or another topic after a change of trim. Not the title that is being typed.
            .onChange(of: chapter.title) { _, title in
                if !focused || (!text.isEmpty && ChapterTitle.line(text) != title) { text = title }
            }
            .onChange(of: focused) { _, on in if !on { text = chapter.title } }
            .accessibilityLabel("Title of the chapter at \(ChapterList.stamp(chapter.seconds))")
    }
}
