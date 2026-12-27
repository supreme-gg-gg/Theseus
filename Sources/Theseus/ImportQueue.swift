import Combine
import Foundation

/// A recording waiting to be imported, being imported, stopped, or ready and not opened yet.
struct ImportItem: Codable, Identifiable, Equatable {
    enum State: String, Codable { case waiting, paused, stopped, finished }

    var id = UUID()
    var title: String
    /// When it was recorded.
    var date: Date
    var seconds: Double
    var audio: String
    /// What is spoken in it (`SessionLanguage.id`). nil: English.
    var language: String? = nil
    /// The project its session goes to once it is ready (`Project.id`).
    var project: String? = nil
    /// Finds the recording again when it was moved or renamed.
    var bookmark: Data? = nil
    /// Its session's folder in the library, once it has started.
    var folder: String? = nil
    var state = State.waiting
    /// Why it stopped, in plain words.
    var problem: String? = nil
    /// It stopped because of the Claude account, so the others did too.
    var account: Bool? = nil
    /// The notification that it is ready, or stopped, was sent.
    var told: Bool? = nil
}

/// The recordings to import, one at a time, saved in the library as imports.json after every change: a quit, a restart or
/// a crash costs nothing, as the import itself is saved too (`ImportRunner`). It knows nothing about windows: `AppModel`
/// says when someone is listening, and hears what happens through the closures below.
@MainActor
final class ImportQueue: ObservableObject {
    static let file = "imports.json"

    @Published private(set) var items: [ImportItem] = []
    /// The import at work now, and which item it is.
    @Published private(set) var runner: ImportRunner?
    private(set) var current: ImportItem.ID?
    /// Someone is listening: that comes first, so imports wait.
    var liveSession = false { didSet { if liveSession != oldValue { objectWillChange.send(); applyPause(); next() } } }

    /// An import started or went on: a copy of its session that is open must give way to this one.
    var onStart: (Session) -> Void = { _ in }
    /// It stopped working on this session: finished, or stopped by a problem.
    var onEnd: (Session, _ finished: Bool) -> Void = { _, _ in }
    /// The session in this folder is about to go to the Trash.
    var onTrash: (URL) -> Void = { _ in }
    /// Nothing is left to do: what is ready and what stopped since the last time.
    var onAllDone: (_ ready: [ImportItem], _ stopped: [ImportItem]) -> Void = { _, _ in }
    // Tests
    var prepare: (ImportRunner) -> Void = { _ in }
    var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }

    private let root: URL
    private var lock: Int32 = -1
    private var cancelled = Set<ImportItem.ID>()
    private var work: Task<Void, Never>?
    private var watch: AnyCancellable?
    private var awake: (token: NSObjectProtocol, sleepless: Bool)?

    init(root: URL? = nil) {
        self.root = root ?? Session.root
        // Only the copy of Theseus that holds the lock imports. Two of them would pay for everything twice.
        if FileManager.default.fileExists(atPath: url.path) { takeLock() }
    }

    private var url: URL { root.appendingPathComponent(Self.file) }

    /// Another copy of Theseus has this library's imports.
    @discardableResult
    private func takeLock() -> Bool {
        if lock >= 0 { return true }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        lock = open(root.appendingPathComponent(".imports.lock").path, O_CREAT | O_RDWR | O_EXLOCK | O_NONBLOCK | O_CLOEXEC, 0o644)
        guard lock >= 0 else { return false }
        items = Files.readJSON(url, as: [ImportItem].self) ?? []
        return true
    }

    /// As when the app quits: what is running is dropped, and the next queue on this library carries on.
    func close() {
        runner?.cancel()
        work?.cancel()
        if lock >= 0 { Darwin.close(lock); lock = -1 }
    }

    // MARK: What there is

    /// Something is being imported or will be, so the app shouldn't quit by itself.
    var hasWork: Bool { runner != nil && !isPaused || !isPaused && items.contains { $0.state == .waiting } }
    /// Recordings that will go to this project are being imported or are next. Not those that are paused or stopped: they
    /// may stay so for days.
    func expects(moreIn project: String) -> Bool { items.contains { $0.state == .waiting && $0.project == project } }
    var isPaused: Bool { items.contains { $0.state == .paused } }

    func folder(of item: ImportItem) -> URL? { item.folder.map { root.appendingPathComponent($0, isDirectory: true) } }

    /// The item whose session is in this folder.
    func item(at path: String) -> ImportItem? {
        items.first { folder(of: $0).map(SessionSummary.canonicalPath) == path }
    }
    /// It is still being made, or its import stopped: nothing may be recorded into it or asked in it.
    func isUnfinished(_ path: String) -> Bool { item(at: path).map { $0.state != .finished } ?? false }
    /// The session being made in this folder right now. A second copy from disk would miss what comes in.
    func session(at path: String) -> Session? {
        guard let s = runner?.session, SessionSummary.canonicalPath(s.dir) == path else { return nil }
        return s
    }

    // MARK: What people do

    /// Adds recordings at the end. False: another copy of Theseus is importing.
    func add(_ new: [ImportItem]) -> Bool {
        guard takeLock() else { return false }
        items += new.map { var i = $0; i.bookmark = try? URL(fileURLWithPath: i.audio).bookmarkData(); return i }
        save()
        next()
        return true
    }

    /// Starts, or carries on with what was left when the app closed.
    func start() { next() }

    /// Pausing the current import holds the others too: nothing is spent until it goes on.
    func pause(_ id: ImportItem.ID) { set(id) { if $0.state == .waiting { $0.state = .paused } }; applyPause() }
    func resume(_ id: ImportItem.ID) { set(id) { if $0.state == .paused { $0.state = .waiting } }; applyPause(); next() }

    /// One that stopped goes on where it was. If it was the account, that goes for all of them.
    func retry(_ id: ImportItem.ID) {
        let account = items.first { $0.id == id }?.account == true
        for i in items.indices where items[i].state == .stopped && (items[i].id == id || account && items[i].account == true) {
            items[i].state = .waiting
            (items[i].problem, items[i].account, items[i].told) = (nil, nil, nil)
        }
        save()
        next()
    }

    /// Takes one off the list. A finished session stays in the library; an unfinished one goes to the Trash. The recording
    /// is never touched.
    func remove(_ id: ImportItem.ID) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        if id == current, let runner {
            cancelled.insert(id)
            runner.cancel()   // `work` clears up once its calls have stopped
            return
        }
        items.removeAll { $0.id == id }
        save()
        if item.state != .finished { discard(folder(of: item)) }
        next()
    }

    /// The finished session in this folder was opened: it needs no place on the list any more. False if it wasn't on it.
    func opened(_ path: String) -> Bool {
        guard let item = item(at: path), item.state == .finished else { return false }
        items.removeAll { $0.id == item.id }
        save()
        return true
    }

    func rename(_ path: String, to title: String) {
        if let item = item(at: path) { set(item.id) { $0.title = title } }
    }

    /// Where the session in this folder goes when it is ready, or nowhere (nil).
    func setProject(_ path: String, to project: String?) {
        if let item = item(at: path) { set(item.id) { $0.project = project } }
    }

    private func discard(_ dir: URL?) {
        guard let dir, FileManager.default.fileExists(atPath: dir.path) else { return }
        onTrash(dir)
        Session.abandonOpen(at: dir)
        try? trash(dir)
    }

    // MARK: One at a time

    private func set(_ id: ImportItem.ID, _ change: (inout ImportItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[i])
        save()
    }

    private func save() { if lock >= 0 { Files.writeJSON(items, to: url) } }

    private func applyPause() {
        if liveSession || isPaused { runner?.pause() } else { runner?.resume() }
        stayAwake()
    }

    private func next() {
        guard lock >= 0, work == nil, !liveSession, !isPaused else { return }
        guard let item = items.first(where: { $0.state == .waiting }) else { return tellWhenDone() }
        current = item.id
        work = Task { await self.importOne(item) }
    }

    private func importOne(_ item: ImportItem) async {
        guard items.contains(where: { $0.id == item.id && $0.state == .waiting }) else {   // removed or paused in the meantime
            (current, work) = (nil, nil)
            return next()
        }
        var problem: ImportProblem?, finished = false
        do {
            let r = try runner(for: item)
            prepare(r)
            set(item.id) { $0.folder = r.session.dir.lastPathComponent }
            runner = r
            watch = r.$status.sink { [weak self] _ in Task { @MainActor in self?.stayAwake() } }
            onStart(r.session)
            if liveSession || isPaused { r.pause() }
            await r.run()
            switch r.status {
            case .finished: finished = true
            case .stopped(let why): problem = why
            default: break
            }
        } catch { problem = error as? ImportProblem ?? .failed(error.localizedDescription) }
        guard !Task.isCancelled else { return }   // the queue was closed

        let session = runner?.session
        (runner, current, watch, work) = (nil, nil, nil, nil)
        stayAwake()
        if cancelled.remove(item.id) != nil {
            items.removeAll { $0.id == item.id }
            save()
            discard(session?.dir)
        } else {
            // Before it is saved as finished: a quit in between only does this again.
            if finished, let session { putInProject(item.id, session) }
            set(item.id) {
                $0.state = finished ? .finished : .stopped
                $0.problem = finished ? nil : problem?.localizedDescription ?? "It was interrupted."
                $0.account = problem?.isAccount == true ? true : nil
            }
            // The others would only get as far.
            if let problem, problem.isAccount {
                for i in items.indices where items[i].state == .waiting {
                    (items[i].state, items[i].problem, items[i].account) = (.stopped, problem.localizedDescription, true)
                }
                save()
            }
            if let session { onEnd(session, finished) }
        }
        next()
    }

    /// The session goes to the project that was chosen, as that choice is now. One that is in a project by then stays there,
    /// and with that project gone it is in none.
    private func putInProject(_ id: ImportItem.ID, _ session: Session) {
        guard let chosen = items.first(where: { $0.id == id })?.project, Project.find(session.meta.project) == nil else { return }
        Project.put(sessionAt: session.dir, in: chosen)
    }

    private func runner(for item: ImportItem) throws -> ImportRunner {
        let audio = find(item)
        // Its folder may have been thrown away in Finder: then it starts again.
        if let dir = folder(of: item), FileManager.default.fileExists(atPath: dir.appendingPathComponent(ImportState.file).path) {
            guard let r = try ImportRunner(dir: dir, audio: audio.path == item.audio ? nil : audio) else {
                throw ImportProblem.failed("What was done so far can't be read. Remove it and import the recording again.")
            }
            return r
        }
        return try ImportRunner(audio: audio, date: item.date, title: item.title, language: .saved(item.language), seconds: item.seconds > 0 ? item.seconds : nil)
    }

    /// Where the recording is now: where it was, or where it was moved to.
    private func find(_ item: ImportItem) -> URL {
        let url = URL(fileURLWithPath: item.audio)
        if FileManager.default.fileExists(atPath: url.path) { return url }
        var stale = false
        guard let moved = item.bookmark.flatMap({ try? URL(resolvingBookmarkData: $0, options: .withoutUI, bookmarkDataIsStale: &stale) }),
              FileManager.default.fileExists(atPath: moved.path), !moved.path.contains("/.Trash/") else { return url }
        return moved
    }

    private func tellWhenDone() {
        let new = items.filter { $0.told != true && ($0.state == .finished || $0.state == .stopped) }
        guard !new.isEmpty else { return }
        for i in items.indices { items[i].told = true }
        save()
        onAllDone(new.filter { $0.state == .finished }, new.filter { $0.state == .stopped })
    }

    /// While an import works the Mac doesn't fall asleep by itself (a closed lid still pauses it). Waiting for the
    /// connection, it may.
    private func stayAwake() {
        let wanted: Bool? = switch runner?.status { case .working: true; case .waiting: false; default: nil }
        guard wanted != awake?.sleepless else { return }
        if let awake { ProcessInfo.processInfo.endActivity(awake.token) }
        awake = wanted.map { (ProcessInfo.processInfo.beginActivity(options: $0 ? .userInitiated : .userInitiatedAllowingIdleSystemSleep, reason: "Importing a recording"), $0) }
    }
    /// Tests: whether the Mac is kept from falling asleep.
    var keepsAwake: Bool { awake?.sleepless == true }
}
