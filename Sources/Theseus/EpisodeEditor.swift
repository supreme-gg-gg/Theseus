import AVFoundation
import AppKit

/// The session an episode is exported from.
struct EpisodeTarget: Identifiable, Equatable {
    var dir: URL
    var title: String
    var id: String { dir.path }
}

/// What the Export Episode sheet works on: the joined takes, the trimmed ends, the suggestions and which of them are
/// cut, the part of the waveform that shows, and playing or saving the result.
@MainActor
final class EpisodeEditor: ObservableObject {
    enum Phase: Equatable {
        case preparing(Double), ready, saving(Double), saved(URL)
        /// The recording can't be opened at all.
        case unusable(String)
    }

    /// Where Suggest Edits has got to. Nothing is transcribed or sent until it is asked for.
    enum Finding: Equatable {
        case notAsked
        /// Transcribing on this Mac, 0...1.
        case listening(Double)
        case asking
        /// Done; `suggestions` may be empty.
        case found
        case needsKey
        case failed(String)

        var isBusy: Bool { switch self { case .listening, .asking: return true; default: return false } }
    }

    @Published private(set) var phase: Phase = .preparing(0)
    @Published private(set) var source: EpisodeSource?
    /// The waveform as the episode will sound, for the stretch `barsWindow`: the level in each of many equal pieces of
    /// it, 0...1 on a scale that doesn't change, so evening out the loudness shows.
    @Published private(set) var bars: [Float] = []
    private(set) var barsWindow: ClosedRange<Double> = 0...0
    /// The part of the recording the waveform shows, in seconds. The whole of it to begin with.
    @Published private(set) var visible: ClosedRange<Double> = 0...0
    /// The trimmed ends and where playing starts, in seconds.
    @Published private(set) var start = 0.0
    @Published private(set) var end = 0.0
    @Published private(set) var position = 0.0
    @Published var evenLoudness = true { didSet { if evenLoudness != oldValue { changed() } } }
    /// Saving failed: shown in the sheet, which stays open.
    @Published private(set) var problem: String?

    @Published private(set) var finding: Finding = .notAsked
    @Published private(set) var suggestions: [EditSuggestion] = []
    /// The suggestions that Cut was pressed on. Only these are left out of the episode.
    @Published private(set) var accepted: Set<String> = []
    /// The suggestion being looked at: the waveform is zoomed to it and its before and after show.
    @Published private(set) var focused: String?
    /// How many seconds of talk are played on each side of a suggestion to judge it.
    @Published var context = 3.0 {
        didSet {
            guard context != oldValue else { return }
            halt()
            showFocused()
        }
    }
    /// The recording's words with their times, once it has been transcribed. They lie under the waveform.
    @Published private(set) var words: [TimedWord] = []
    /// Where each word begins for a listener, which is where it is written under the waveform. One for each of `words`.
    private(set) var wordStarts: [Double] = []

    /// Takes the recording's words, and works out off the main thread where each is heard: an hour has twelve
    /// thousand of them.
    private func take(_ heard: [TimedWord]) async {
        let quiet = quiet
        let starts = await Task.detached(priority: .userInitiated) { quiet?.starts(of: heard) ?? heard.map(\.start) }.value
        wordStarts = starts
        words = heard
        chapterPlan = nil
        if showsChapters { makeChapters() }
    }

    /// The middle of word `i` as it is heard: a stretch that holds it takes the word out.
    func middle(ofWord i: Int) -> Double {
        let from = wordStarts[i]
        return (from + (i + 1 < words.count ? max(from, wordStarts[i + 1]) : max(from, words[i].end))) / 2
    }
    /// Where the recording is quiet, for placing words and edges. Worked out when the recording is opened.
    private var quiet: EpisodeQuiet?
    /// Transcribing only for the words, 0...1: Show Words, or the chapters.
    @Published private(set) var hearingWords: Double?
    /// Transcribing for the words gave none.
    @Published private(set) var heardNothing = false

    /// The Chapters sheet, over this one.
    @Published private(set) var showsChapters = false
    /// Where the map's topics start in the recording; nil until the Chapters sheet has asked for it.
    @Published private(set) var chapterPlan: ChapterPlan?
    /// Titles edited and chapters taken out by hand.
    @Published private(set) var chapterChanges = SavedChapters(takes: [])
    /// The topics of the session's map. nil when it has none.
    @Published private(set) var chapterTopics: ChapterTopics?
    private var chaptersBefore: SavedChapters?
    private var planning: Task<Void, Never>?

    /// What is playing, or about to once its sound is ready. Set the moment a button is pressed, so it answers at once.
    enum Playing: Equatable {
        /// The episode as it will be saved.
        case episode
        /// The seconds around a suggestion as they were recorded, its words included.
        case original(String)
        /// The same seconds with its words left out.
        case withCut(String)
    }
    @Published private(set) var playing: Playing?
    /// The two ways to hear a suggestion.
    enum Listen: Equatable { case original, withCut }
    /// The listen button that was pressed, until what it started has played or is stopped.
    @Published private(set) var listening: Listen?

    let target: EpisodeTarget
    let player: EpisodePlayer
    static let shortest = 1.0
    nonisolated static let barCount = 220
    /// The waveform never shows less than this, however far it is zoomed in.
    static let closest = 4.0
    /// Under this many seconds on screen, the words fit beside each other under the waveform.
    static let wordsFitUnder = 24.0
    /// A word the recognizer gave less confidence than this is marked as unsure.
    nonisolated static let unsure = 0.3
    /// Saving.
    private var work: Task<Void, Never>?
    /// A press on a play button, until its sound starts.
    private var starting: Task<Void, Never>?
    private var finder: Task<Void, Never>?
    private var redraw: Task<Void, Never>?
    private var cut: EpisodeSource.Cut?
    /// Where the playhead was when a suggestion began to play. It goes back there after: hearing one is a look
    /// aside, and Play carries on from where it was.
    private var playheadBefore: Double?
    /// `cut` being worked out, and the state it is for.
    private var making: (revision: Int, task: Task<EpisodeSource.Cut?, Never>)?
    /// The waveform being drawn from `cut`.
    private var drawing: Task<Void, Never>?
    /// What each block of the recording is multiplied by in `cut`, for drawing.
    private var barGains: [Float]?
    private var barsAsked = 0
    /// Goes up with every change to what is kept, so work on an older state is thrown away.
    private var revision = 0

    init(_ target: EpisodeTarget) {
        self.target = target
        player = EpisodePlayer()
        player.onPosition = { [weak self] in self?.played(to: $0) }
        player.onStop = { [weak self] in self?.stopped() }
    }

    func load() async {
        guard source == nil else { return }
        do {
            let s = try await EpisodeSource.load(session: target.dir) { [weak self] done in
                Task { @MainActor [weak self] in
                    if case .preparing(let before) = self?.phase, done - before >= 0.01 { self?.phase = .preparing(done) }
                }
            }
            end = s.seconds
            visible = 0...s.seconds
            source = s
            if let saved = SavedEdits.load(in: target.dir) {
                suggestions = saved.suggestions
                accepted = Set(saved.accepted).intersection(saved.suggestions.map(\.id))
                finding = .found
            }
            quiet = await Task.detached(priority: .userInitiated) { EpisodeQuiet(s.levels) }.value
            let dir = target.dir
            chapterTopics = await Task.detached(priority: .userInitiated) { ChapterTopics(session: dir) }.value
            chapterChanges = SavedChapters.load(in: dir)
            await take(SavedWords.load(in: target.dir) ?? [])
            _ = await currentCut()
            await drawing?.value   // the sheet opens with its waveform drawn
            if !s.unreadable.isEmpty { problem = "Left out because it can’t be read: \(s.unreadable.joined(separator: ", "))" }
            phase = .ready
        } catch is CancellationError {
        } catch { phase = .unusable(error.localizedDescription) }
    }

    var length: Double { source?.seconds ?? 0 }
    var canEdit: Bool { switch phase { case .ready, .saved: return true; default: return false } }

    /// The stretch of the recording a suggestion takes out: as suggested, or as its edges were moved.
    func range(of s: EditSuggestion) -> ClosedRange<Double> { s.range }

    /// The stretches that are cut from the episode, in order.
    var removed: [ClosedRange<Double>] { suggestions.filter { accepted.contains($0.id) }.map(range) }

    /// How much of the episode the cuts take out, in seconds.
    var removedSeconds: Double { removed.reduce(0) { $0 + max(0, min($1.upperBound, end) - max($1.lowerBound, start)) } }

    /// How long the saved episode will be: between the trimmed ends, less what is cut.
    var episodeLength: Double { end - start - removedSeconds }

    // MARK: Trim

    func setStart(_ s: Double) {
        guard canEdit else { return }
        start = max(0, min(s, end - Self.shortest))
        changed()
        position = start   // so Play lets you hear the new beginning
    }

    func setEnd(_ s: Double) {
        guard canEdit else { return }
        end = min(length, max(s, start + Self.shortest))
        changed()
        position = max(start, end - 3)   // and the new ending
    }

    // MARK: The playhead

    /// Puts the playhead down: a click on the waveform. The episode goes on playing from there if it was playing.
    /// Inside a stretch that is cut there is nothing to play, so it goes to where the talk carries on.
    func seek(_ s: Double) {
        let wasPlaying = playing == .episode
        halt()
        position = kept(max(start, min(s, end)))
        if wasPlaying { play() }
    }

    /// Moves the playhead a little: the arrow keys.
    func nudge(by seconds: Double) {
        guard canEdit else { return }
        var to = max(start, min(position + seconds, end))
        // Stepping backwards into a cut would be pushed forwards out of it again.
        if seconds < 0, let r = removed.first(where: { $0.lowerBound < to && to < $0.upperBound }) { to = max(start, r.lowerBound) }
        seek(to)
        show(position)
    }

    /// `s`, or the end of the cut stretch it is in.
    private func kept(_ s: Double) -> Double {
        removed.first { $0.lowerBound < s && s < $0.upperBound }.map { min(end, $0.upperBound) } ?? s
    }

    // MARK: What the waveform shows

    var isZoomed: Bool { length > 0 && visible.upperBound - visible.lowerBound < length - 0.01 }
    /// Whether the words under the waveform have room.
    var wordsFit: Bool { length > 0 && visible.upperBound - visible.lowerBound <= Self.wordsFitUnder }

    /// Shows `seconds` of the recording around `centre`, kept inside it.
    private func show(around centre: Double, seconds: Double) {
        guard length > 0 else { return }
        let span = min(length, max(min(Self.closest, length), seconds))
        let lower = max(0, min(centre - span / 2, length - span))
        visible = lower...(lower + span)
        drawBars()
    }

    /// Makes sure `s` is on screen, moving the view as little as it takes.
    private func show(_ s: Double) {
        let span = visible.upperBound - visible.lowerBound
        if s < visible.lowerBound { show(around: s + span * 0.4, seconds: span) }
        else if s > visible.upperBound { show(around: s - span * 0.4, seconds: span) }
    }

    /// Zooms in (`factor` over 1) or out, around the playhead when it is on screen and around the middle otherwise.
    func zoom(by factor: Double, around point: Double? = nil) {
        guard length > 0, factor > 0 else { return }
        let span = visible.upperBound - visible.lowerBound
        let anchor = point ?? (visible.contains(position) ? position : (visible.lowerBound + visible.upperBound) / 2)
        let new = min(length, max(min(Self.closest, length), span / factor))
        // The anchor stays where it is on screen.
        let share = span > 0 ? (anchor - visible.lowerBound) / span : 0.5
        show(around: anchor - share * new + new / 2, seconds: new)
    }

    func showWholeEpisode() {
        guard length > 0 else { return }
        visible = 0...length
        drawBars()
    }

    /// The focused suggestion with the talk that is played either side of it, and a little more.
    func showFocused() {
        guard let s = focusedSuggestion else { return }
        let r = range(of: s)
        show(around: (r.lowerBound + r.upperBound) / 2, seconds: r.upperBound - r.lowerBound + 2 * context + 2)
    }

    /// Moves the view sideways: a scroll on the waveform.
    func scroll(by seconds: Double) {
        guard isZoomed else { return }
        let span = visible.upperBound - visible.lowerBound
        show(around: (visible.lowerBound + visible.upperBound) / 2 + seconds, seconds: span)
    }

    /// Where playing has got to. When zoomed in, the view turns the page as the playhead leaves it.
    private func played(to s: Double) {
        position = s
        guard isZoomed, playing != nil, !visible.contains(s) else { return }
        let span = visible.upperBound - visible.lowerBound
        show(around: s + span * 0.4, seconds: span)
    }

    // MARK: Working out what is kept

    private func changed() {
        halt()
        cut = nil
        revision += 1
        making?.task.cancel()   // nobody wants the cut for the state before
        making = nil
        problem = nil
        if case .saved = phase { phase = .ready }
        position = kept(position)
        // The waveform follows, once a drag has stopped changing it many times a second.
        redraw?.cancel()
        redraw = Task {
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { _ = await currentCut() }
        }
    }

    /// The stretch to play or save. Working out an hour's gain curve takes a moment, so it happens off the main thread
    /// and once for each state: whoever asks meanwhile waits for the same one, and a change of state stops it. nil only
    /// when there is no recording, or the sheet has closed.
    private func currentCut() async -> EpisodeSource.Cut? {
        while true {
            if let cut { return cut }
            guard let source else { return nil }
            let mine = revision
            let task: Task<EpisodeSource.Cut?, Never>
            if let making, making.revision == mine {
                task = making.task
            } else {
                let (a, b, even, out) = (start, end, evenLoudness, removed)
                task = Task.detached(priority: .userInitiated) {
                    let made = source.cut(from: a, to: b, removing: out, evenLoudness: even)
                    return Task.isCancelled ? nil : made
                }
                making?.task.cancel()
                making = (mine, task)
            }
            let made = await task.value
            if mine != revision { continue }   // changed meanwhile: the cut for the new state is the one wanted
            guard let made else { return nil }
            if cut == nil {
                cut = made
                making = nil
                draw(made, from: source)
            }
            return made
        }
    }

    /// The waveform follows the cut a moment later, so that a press on play never waits for a drawing.
    private func draw(_ cut: EpisodeSource.Cut, from source: EpisodeSource) {
        let mine = revision
        drawing?.cancel()
        drawing = Task {
            let gains = await Task.detached(priority: .userInitiated) { cut.blockGains(count: source.levels.peak.count) }.value
            guard mine == revision, !Task.isCancelled else { return }
            barGains = gains
            await drawBars().value
        }
    }

    /// Draws the bars for what shows now. The newest request wins.
    @discardableResult
    private func drawBars() -> Task<Void, Never> {
        barsAsked += 1
        let mine = barsAsked
        let window = visible, gains = barGains
        return Task {
            guard let source, window.upperBound > window.lowerBound else { return }
            let bars = await Task.detached(priority: .userInitiated) {
                let perSecond = EpisodeLevels.sampleRate / Double(EpisodeLevels.blockFrames)
                let peaks = source.levels.peak
                let a = max(0, min(peaks.count, Int(window.lowerBound * perSecond)))
                let b = max(a, min(peaks.count, Int((window.upperBound * perSecond).rounded(.up))))
                return EpisodeEditor.bars(peaks, gains: gains, in: a..<b, count: EpisodeEditor.barCount)
            }.value
            if mine == barsAsked {
                barsWindow = window
                self.bars = bars
            }
        }
    }

    // MARK: Suggested edits

    /// Transcribes the episode on this Mac and asks Claude where a speaker broke off and started again.
    func suggestEdits() {
        guard let source, canEdit, !finding.isBusy, hearingWords == nil else { return }
        finding = .listening(0)
        let dir = target.dir
        let heard: @Sendable (Double) -> Void = { [weak self] done in
            Task { @MainActor [weak self] in
                if case .listening(let before) = self?.finding, done - before >= 0.01 { self?.finding = .listening(done) }
            }
        }
        let asking: @Sendable () -> Void = { [weak self] in
            Task { @MainActor [weak self] in if self?.finding.isBusy == true { self?.finding = .asking } }
        }
        finder = Task {
            // Asked first: without a key there is no point in transcribing for a minute.
            guard await Credentials.shared.current() != nil else { finding = .needsKey; return }
            do {
                let found = try await EditFinder.find(in: source, heard: heard, asking: asking)
                guard !Task.isCancelled else { return }
                await take(found.words)
                guard !Task.isCancelled else { return }
                let before = removed
                suggestions = found.suggestions
                accepted = []
                focused = nil
                finding = .found
                SavedEdits(takes: SavedEdits.takes(in: dir), suggestions: found.suggestions, model: found.model, cost: found.usage.cost).save(in: dir)
                SavedWords.save(found.words, in: dir)
                // Nothing is cut yet, so the episode is as it was and goes on playing, unless cuts from an earlier
                // search have just gone.
                if removed != before { changed() }
            } catch is CancellationError {
                finding = .notAsked
            } catch let e as LLMError where e.kind == .noCredentials {
                finding = .needsKey
            } catch {
                finding = Task.isCancelled ? .notAsked : .failed(error.localizedDescription)
            }
        }
    }

    /// Transcribes the recording on this Mac only to show its words under the waveform: for suggestions that were
    /// saved before the words were kept. Nothing is sent anywhere.
    func showWords() {
        guard let source, canEdit, words.isEmpty, hearingWords == nil, !finding.isBusy else { return }
        hearingWords = 0
        heardNothing = false
        let dir = target.dir
        let heard: @Sendable (Double) -> Void = { [weak self] done in
            Task { @MainActor [weak self] in
                if let before = self?.hearingWords, done - before >= 0.01 { self?.hearingWords = done }
            }
        }
        finder = Task {
            defer { hearingWords = nil }
            let heardWords = EditRules.tidied((try? await source.words(progress: heard)) ?? [])
            guard !Task.isCancelled else { return }
            guard !heardWords.isEmpty else { heardNothing = true; return }
            await take(heardWords)
            SavedWords.save(words, in: dir)
        }
    }

    // MARK: Chapters

    /// Opens the list of chapters, and makes it the first time.
    func openChapters() {
        guard canEdit, chapterTopics != nil else { return }
        halt()
        chaptersBefore = chapterChanges
        showsChapters = true
        makeChapters()
    }

    /// Closes it. `keeping` false: titles and chapters are as they were when it opened.
    func closeChapters(keeping: Bool = true) {
        if !keeping, let chaptersBefore, chaptersBefore != chapterChanges {
            chapterChanges = chaptersBefore
            chapterChanges.save(in: target.dir)
        }
        chaptersBefore = nil
        showsChapters = false
    }

    /// Finds the map's topics in the recording's words, which are transcribed first if they haven't been. Does nothing
    /// when that is done or going on.
    func makeChapters() {
        guard chapterPlan == nil, planning == nil, let chapterTopics else { return }
        guard !words.isEmpty else { showWords(); return }
        let words = words, quiet = quiet
        planning = Task {
            let plan = await Task.detached(priority: .userInitiated) { chapterTopics.plan(words: words, quiet: quiet) }.value
            planning = nil
            if self.words == words { chapterPlan = plan } else { makeChapters() }
        }
    }

    /// The chapters of the episode as it is trimmed and cut now; nil until they are made.
    var chapters: [Chapter]? {
        guard let chapterPlan, let source else { return nil }
        let now = source.cut(from: start, to: end, removing: removed, evenLoudness: false)
        return chapterPlan.chapters(in: now, titles: chapterChanges.titles, removed: chapterChanges.removed)
    }

    /// An empty title is the suggested one again.
    func setChapterTitle(_ id: Int, _ title: String) {
        let title = ChapterTitle.line(title)
        chapterChanges.titles[id] = title.isEmpty ? nil : title
        chapterChanges.save(in: target.dir)
    }

    /// Takes a chapter out of the list: its talk joins the chapter before.
    func removeChapter(_ id: Int) {
        chapterChanges.removed.insert(id)
        chapterChanges.save(in: target.dir)
    }

    var chaptersAreChanged: Bool { !chapterChanges.titles.isEmpty || !chapterChanges.removed.isEmpty }

    /// Puts back every chapter and title as they were made from the map.
    func resetChapters() {
        chapterChanges = SavedChapters(takes: SavedEdits.takes(in: target.dir))
        chapterChanges.save(in: target.dir)
    }

    func copyChapters(to board: NSPasteboard = .general) {
        board.clearContents()
        board.setString(ChapterList.text(chapters ?? []), forType: .string)
    }

    func saveChapters(to url: URL) throws {
        try ChapterList.text(chapters ?? []).write(to: url, atomically: true, encoding: .utf8)
    }

    func isCut(_ s: EditSuggestion) -> Bool { accepted.contains(s.id) }

    /// Cut, or put back. The choice is saved with the suggestions.
    func setCut(_ s: EditSuggestion, _ on: Bool) {
        guard canEdit, on != accepted.contains(s.id) else { return }
        if on { accepted.insert(s.id) } else { accepted.remove(s.id) }
        persist()
        changed()
    }

    private func persist() {
        guard var saved = SavedEdits.load(in: target.dir) else { return }
        saved.suggestions = suggestions
        saved.accepted = suggestions.map(\.id).filter(accepted.contains)
        saved.save(in: target.dir)
    }

    // MARK: Moving a suggestion's edges

    enum Edge { case start, end }
    /// A cut is never shorter than this, and two never closer.
    static let shortestCut = 0.1, apart = 0.05

    /// The places near `t` where this edge of a cut sits well: the quiet before each word, where the finder would
    /// have put it, or without the words any quiet moment.
    private func restingPlaces(for edge: Edge, near t: Double, within: Double) -> [Double] {
        guard let quiet else { return [] }
        if words.isEmpty { return quiet.moments(in: max(0, t - within)...min(length, t + within)) }
        let first = max(1, words.partitioningIndex { $0.start >= t - within - 1 })
        var out: [Double] = []
        for i in first..<words.count {
            if words[i].start > t + within + 1 { break }
            let at = quiet.edge(between: words[i - 1], and: words[i], keeping: edge == .start ? .first : .second)
            if abs(at - t) <= within { out.append(at) }
        }
        return out
    }

    /// Moves an edge of the chosen suggestion to `t`, or to a resting place within `snap` seconds of it. It stays
    /// inside the recording, clear of its neighbours and on its own side of the other edge. Call `edgesMoved` when
    /// the drag is over.
    func moveEdge(_ edge: Edge, to t: Double, snap: Double = 0) {
        guard canEdit, let i = suggestions.firstIndex(where: { $0.id == focused }) else { return }
        let s = suggestions[i], now = s.range
        var to = t
        if snap > 0, let near = restingPlaces(for: edge, near: t, within: snap).min(by: { abs($0 - t) < abs($1 - t) }) { to = near }
        let others = suggestions.filter { $0.id != s.id }.map(\.range)
        var moved = EditSuggestion.Edges(start: now.lowerBound, end: now.upperBound)
        switch edge {
        case .start:
            let floor = others.filter { $0.upperBound <= now.lowerBound + 0.001 }.map(\.upperBound).max().map { $0 + Self.apart } ?? 0
            moved.start = max(floor, min(to, now.upperBound - Self.shortestCut))
        case .end:
            let ceiling = others.filter { $0.lowerBound >= now.upperBound - 0.001 }.map(\.lowerBound).min().map { $0 - Self.apart } ?? length
            moved.end = min(ceiling, max(to, now.lowerBound + Self.shortestCut))
        }
        let asSuggested = abs(moved.start - s.start) < 0.001 && abs(moved.end - s.end) < 0.001
        let adjusted = asSuggested ? nil : moved
        guard adjusted != s.adjusted else { return }
        suggestions[i].adjusted = adjusted
        // What is cut has changed only if this one is cut; otherwise the episode plays on as it was.
        if accepted.contains(s.id) { changed() } else { halt() }
    }

    /// A drag of an edge is over: the edges are saved with the choice.
    func edgesMoved() { persist() }

    /// Moves an edge to the next resting place (`by` 1) or the one before (−1): a word at a time where the words
    /// are known.
    func stepEdge(_ edge: Edge, by direction: Int) {
        guard let s = focusedSuggestion else { return }
        let at = edge == .start ? s.range.lowerBound : s.range.upperBound
        let places = restingPlaces(for: edge, near: at, within: 3).filter { direction > 0 ? $0 > at + 0.02 : $0 < at - 0.02 }
        let to = (direction > 0 ? places.min() : places.max()) ?? at + Double(direction) * 0.05
        // A step that would leave nothing between the edges is not taken.
        let other = edge == .start ? s.range.upperBound : s.range.lowerBound
        guard abs(other - to) >= Self.shortestCut * 2, edge == .start ? to < other : to > other else { return }
        moveEdge(edge, to: to)
        persist()
    }

    /// Puts the chosen suggestion's edges back where they were suggested.
    func resetEdges() {
        guard canEdit, let i = suggestions.firstIndex(where: { $0.id == focused }), suggestions[i].adjusted != nil else { return }
        suggestions[i].adjusted = nil
        persist()
        if accepted.contains(suggestions[i].id) { changed() } else { halt() }
    }

    // MARK: Looking at one suggestion

    var focusedSuggestion: EditSuggestion? { focused.flatMap { id in suggestions.first { $0.id == id } } }

    /// Chooses a suggestion to look at (nil: none). The waveform zooms to it and the playhead goes to just before it,
    /// so that Play is also about this place.
    /// A click on a suggestion's row: chooses it, or if it is the chosen one already, shows it on the waveform again.
    func choose(_ id: String) {
        if id == focused { showFocused() } else { focus(id) }
    }

    func focus(_ id: String?) {
        guard id != focused else { return }
        halt()
        focused = suggestions.contains { $0.id == id } ? id : nil
        guard let s = focusedSuggestion else { return }
        showFocused()
        position = kept(max(start, min(range(of: s).lowerBound - context, end)))
    }

    /// The suggestion after the focused one (`by` 1) or before it (−1); the first when none is focused.
    func focusNext(by step: Int = 1) {
        guard !suggestions.isEmpty else { return }
        let at = suggestions.firstIndex { $0.id == focused }
        let next = at.map { max(0, min(suggestions.count - 1, $0 + step)) } ?? 0
        focus(suggestions[next].id)
    }

    /// A suggestion as a line of talk: the words before it, the words it takes out, and the words after.
    func talk(around s: EditSuggestion) -> (before: String, removed: String, after: String) {
        if s.adjusted != nil, !words.isEmpty {
            // Its edges were moved: the words that go are the ones between them now.
            let r = s.range
            let from = Array(words.indices).partitioningIndex { middle(ofWord: $0) >= r.lowerBound }
            let to = Array(words.indices).partitioningIndex { middle(ofWord: $0) > r.upperBound }
            func text(_ part: ArraySlice<TimedWord>) -> String { part.map(\.text).joined(separator: " ") }
            return (text(words[max(0, from - 8)..<from]), text(words[from..<max(from, to)]), text(words[max(from, to)...].prefix(8)))
        }
        var before = s.before ?? ""
        if before.isEmpty, !words.isEmpty {
            // Saved before the words before a cut were kept: found again by their times.
            let upTo = words.partitioningIndex { ($0.start + $0.end) / 2 >= s.start }
            before = words[max(0, upTo - 8)..<upTo].map(\.text).joined(separator: " ")
        }
        return (before, s.removed, s.then)
    }

    /// Plays a few seconds around a suggestion: as recorded, or with its words left out. The same button again
    /// stops it.
    func listen(to s: EditSuggestion, _ what: Listen) {
        let wasThis = listening == what && playingSuggestion == s.id
        halt()
        guard !wasThis, source != nil else { return }
        if focused != s.id { focus(s.id) }
        listening = what
        playheadBefore = position
        begin(what == .withCut ? .withCut(s.id) : .original(s.id))
    }

    /// The suggestion being played, in either version.
    var playingSuggestion: String? {
        switch playing { case .original(let id), .withCut(let id): return id; default: return nil }
    }

    private func begin(_ version: Playing) {
        playing = version
        starting = Task {
            guard let id = playingSuggestion, let s = suggestions.first(where: { $0.id == id }),
                  let source, let whole = await currentCut(), !Task.isCancelled else {
                if !Task.isCancelled { stopped() }
                return
            }
            let r = range(of: s)
            let from = max(start, r.lowerBound - context), to = min(end, r.upperBound + context)
            guard to > from else { stopped(); return }
            // Whichever version the episode already is plays as the episode does. The other has just these seconds
            // worked out, not the whole episode again: waiting for that on every press made a button seem dead.
            let original = version == .original(id)
            let cut: EpisodeSource.Cut
            if original != accepted.contains(id) {
                cut = whole
            } else {
                let rate = EpisodeLevels.sampleRate
                let others = suggestions.filter { accepted.contains($0.id) && $0.id != id }.map { source.frames(range(of: $0)) }
                cut = source.part(of: whole, removing: original ? others : others + [source.frames(r)],
                                  from: Int(from * rate), to: Int((to * rate).rounded(.up)))
            }
            do { try player.play(source, cut, from: from, to: to) } catch {
                problem = "Couldn’t play: \(error.localizedDescription)"
                stopped()
            }
        }
    }

    // MARK: Play

    /// The play button and the Space key: plays the episode from the playhead, or stops whatever is playing.
    func togglePlay() {
        if playing != nil { halt() } else { play() }
    }

    private func play() {
        halt()
        guard source != nil else { return }
        playing = .episode
        starting = Task {
            guard let source, let cut = await currentCut(), !Task.isCancelled else {
                if !Task.isCancelled { stopped() }
                return
            }
            if position >= end - 0.05 || position < start { position = start }
            do { try player.play(source, cut, from: position) } catch {
                problem = "Couldn’t play: \(error.localizedDescription)"
                stopped()
            }
        }
    }

    /// Stops what is playing, and a press that hasn't got as far as sound yet.
    func halt() {
        starting?.cancel()
        starting = nil
        listening = nil
        player.stop()
        stopped()
    }

    /// Nothing is playing any more: stopped, or played to its end.
    private func stopped() {
        playing = nil
        listening = nil
        if let before = playheadBefore { position = max(start, min(before, end)) }
        playheadBefore = nil
    }

    // MARK: Save

    func save(to url: URL) {
        guard let source, canEdit else { return }
        halt()
        problem = nil
        phase = .saving(0)
        work?.cancel()
        let progress: @Sendable (Double) -> Void = { [weak self] done in
            Task { @MainActor [weak self] in
                if case .saving(let before) = self?.phase, done - before >= 0.01 { self?.phase = .saving(done) }
            }
        }
        work = Task {
            do {
                guard let cut = await currentCut() else { phase = .ready; return }
                try await source.export(cut, to: url, progress: progress)
                phase = .saved(url)
            } catch is CancellationError { phase = .ready }
            catch {
                problem = "Couldn’t save the episode: \(error.localizedDescription)"
                phase = .ready
            }
        }
    }

    func close() {
        work?.cancel()
        finder?.cancel()
        planning?.cancel()
        redraw?.cancel()
        drawing?.cancel()
        halt()
        making?.task.cancel()
        making = nil
    }

    /// The waveform's bars: the average level of each of `count` equal pieces of `blocks` (all of it by default) with
    /// `gains` applied (one per level; nil for the recording as it is), in dB on a fixed scale from −48 (0) to full
    /// level (1). The scale never follows the recording, so turning Even Out Loudness on shows both the loud moments
    /// coming down and the whole episode getting louder or quieter.
    nonisolated static func bars(_ peaks: [Float], gains: [Float]? = nil, in blocks: Range<Int>? = nil, count: Int) -> [Float] {
        let blocks = blocks ?? 0..<peaks.count
        guard !blocks.isEmpty, count > 0 else { return [] }
        // The average, not the highest: in a long episode every stretch has a high peak, and pauses would not show.
        return (0..<count).map { i in
            let a = blocks.lowerBound + i * blocks.count / count
            let b = min(max(a + 1, blocks.lowerBound + (i + 1) * blocks.count / count), blocks.upperBound)
            var sum: Float = 0
            if let gains { for j in a..<b { sum += peaks[j] * gains[j] } } else { for j in a..<b { sum += peaks[j] } }
            let dB = 20 * log10(max(sum / Float(b - a), 1e-6))
            return max(0, min(1, 1 + dB / barFloor))
        }
    }

    /// The level, in dB under full, at which a bar has no height.
    nonisolated static let barFloor: Float = 48

    /// 1:02:03.5, or 2:03.5 under an hour.
    nonisolated static func time(_ seconds: Double, tenths: Bool = true) -> String {
        let t = Int((seconds * 10).rounded(tenths ? .toNearestOrAwayFromZero : .down))
        let s = t / 10
        let clock = s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
        return tenths ? clock + ".\(t % 10)" : clock
    }
}

extension Array {
    /// The index of the first element for which `belongs` is true, in an array where all those come after the rest.
    func partitioningIndex(where belongs: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if belongs(self[mid]) { high = mid } else { low = mid + 1 }
        }
        return low
    }
}

/// Plays a cut exactly as it will be saved, half a second at a time.
@MainActor
final class EpisodePlayer: ObservableObject {
    @Published private(set) var isPlaying = false
    /// Where playing has got to, in seconds of the whole recording.
    var onPosition: ((Double) -> Void)?
    var onStop: (() -> Void)?

    let engine = AVAudioEngine()
    private var node: AVAudioPlayerNode?
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private var generation = 0
    private var next = 0
    private var first = 0
    private var last = 0
    private static let chunk = 24_000, ahead = 4

    /// Plays `cut` from `seconds` of the recording to its end, or to `end`. What is cut out is stepped over.
    func play(_ source: EpisodeSource, _ cut: EpisodeSource.Cut, from seconds: Double, to end: Double? = nil) throws {
        stop()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        self.node = node
        try engine.connectNode(node, to: engine.mainMixerNode, format: EpisodeSource.format)
        first = cut.advanced(max(cut.frames.lowerBound, Int(seconds * EpisodeLevels.sampleRate)), by: 0)
        last = min(cut.frames.upperBound, end.map { Int($0 * EpisodeLevels.sampleRate) } ?? cut.frames.upperBound)
        next = first
        let mine = generation
        for _ in 0..<Self.ahead { schedule(source, cut, mine) }
        do {
            try engine.start()
            try node.playAudio()
        } catch { stop(); throw error }
        isPlaying = true
        // Headphones unplugged: stop, rather than carry on out loud.
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            Task { @MainActor [weak self] in if self?.engine.isRunning == false { self?.stop() } }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.report(cut) }
        }
    }

    private func schedule(_ source: EpisodeSource, _ cut: EpisodeSource.Cut, _ mine: Int) {
        guard mine == generation, let node, next < last,
              let b = try? source.read(cut, at: next, count: min(Self.chunk, cut.played(from: next, to: last))) else { return }
        next = cut.advanced(next, by: Int(b.frameLength))
        node.scheduleBuffer(b, completionCallbackType: .dataConsumed) { [weak self] _ in
            Task { @MainActor [weak self] in self?.schedule(source, cut, mine) }
        }
    }

    private func report(_ cut: EpisodeSource.Cut) {
        guard let node, let t = node.lastRenderTime, t.isSampleTimeValid, let p = node.playerTime(forNodeTime: t) else { return }
        let played = max(0, Int(Double(p.sampleTime) / p.sampleRate * EpisodeLevels.sampleRate))
        let at = cut.advanced(first, by: played)
        onPosition?(Double(max(first, min(at, last))) / EpisodeLevels.sampleRate)
        if at >= last || played >= cut.played(from: first, to: last) { stop() }
    }

    func stop() {
        generation += 1
        timer?.invalidate()
        timer = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if let node {
            node.stop()
            engine.stop()
            engine.detach(node)
        }
        node = nil
        if isPlaying {
            isPlaying = false
            onStop?()
        }
    }
}
