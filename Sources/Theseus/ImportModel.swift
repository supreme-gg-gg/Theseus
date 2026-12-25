import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

/// Importing recordings, as the app sees it: files come in here, and the queue (`ImportQueue`) hears whether someone is
/// listening and says when a session is ready.
extension AppModel {
    func startImports() {
        imports.onStart = { [weak self] s in
            guard let self else { return }
            // A copy of it was open since before Try Again, or a relaunch: this is the one that fills in.
            if SessionSummary.canonicalPath(session.dir) == SessionSummary.canonicalPath(s.dir) { replaceSession(with: s) }
            refreshLibrary()
        }
        imports.onEnd = { [weak self] s, finished in
            guard let self else { return }
            if finished, session === s, let fresh = Session.open(dir: s.dir, review: true) { replaceSession(with: fresh) }
            Project.refresh(sessionAt: s.dir)   // it may have been put in one meanwhile
            refreshLibrary()
            compareImported(finished ? SessionSummary.load(dir: s.dir)?.project : nil)
        }
        imports.onTrash = { [weak self] dir in
            guard let self else { return }
            if let s = SessionSummary.load(dir: dir) { project(id: s.project)?.forget(session: s.id) }
            leave(dir)
            Task { self.refreshLibrary() }   // once it is gone
        }
        imports.onAllDone = { ready, stopped in ImportNotice.shared.tell(ready, stopped) }
        ImportNotice.shared.open = { [weak self] path in self?.openFromNotice(path) }
        imports.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
            Task { @MainActor [weak self] in self?.compareImported() }   // the last one may have been removed or paused
        }.store(in: &cancellables)
        objectWillChange.sink { [weak self] _ in
            Task { @MainActor [weak self] in   // once it has changed
                guard let self, imports.liveSession != isListening else { return }
                imports.liveSession = isListening
            }
        }.store(in: &cancellables)
        imports.start()
    }

    /// Connects imported sessions to the others in their project, once no more are coming into it.
    private func compareImported(_ project: String? = nil) {
        if let project { importedInto.insert(project) }
        for p in importedInto where !imports.expects(moreIn: p) { importedInto.remove(p); filer.file(p) }
    }

    /// The open session is an import that isn't finished: nothing may be recorded into it or asked in it.
    var importingOpenSession: Bool { imports.isUnfinished(SessionSummary.canonicalPath(session.dir)) }
    /// And it is what is on screen. On a project's page, Listen starts another session and Ask is about the project.
    var importOnScreen: Bool { shownProject == nil && importingOpenSession }

    // MARK: Adding

    static func isRecording(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType ?? UTType(filenameExtension: url.pathExtension))?.conforms(to: .audio) ?? false
    }

    /// Import Recordings: in the File menu, above the sidebar, in an empty session, and on a project (`to`).
    func pickRecordings(to project: Project? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        panel.message = "Choose one or more recordings. Hold ⌘ to choose several."
        panel.prompt = "Import"
        guard panel.runModal() == .OK else { return }
        addFiles(panel.urls, to: project)
    }

    /// Files dropped on the window or chosen: the recordings go to the import sheet. False if there was nothing to use.
    /// `project`: they were dropped on it. Otherwise they go to the one whose page is shown, if any; the sheet can change it.
    @discardableResult
    func addFiles(_ urls: [URL], to project: Project? = nil) -> Bool {
        let sessions = urls.filter { $0.pathExtension.lowercased() == SessionFile.fileExtension }, recordings = urls.filter(Self.isRecording)
        sessions.forEach { receive($0) }
        let new = recordings.filter { url in !importDrafts.contains { $0.url == url } }.map(ImportDraft.init)
        if new.isEmpty, sessions.isEmpty, recordings.isEmpty {
            if let first = urls.first { notice = ("Can’t import “\(first.lastPathComponent)”", "Theseus imports audio files, such as M4A, MP3 and WAV.") }
            return false
        }
        if importDrafts.isEmpty {
            importLanguage = .preferred   // as a new session
            importProject = (project ?? shownProject)?.id
        } else if let project { importProject = project.id }
        importDrafts += new
        for draft in new {
            Task {
                let date = await Recording.date(of: draft.url)
                let seconds = await Task.detached { try? Recording.seconds(of: draft.url) }.value
                guard let i = importDrafts.firstIndex(where: { $0.id == draft.id }) else { return }
                if let date { importDrafts[i].date = date }
                importDrafts[i].seconds = seconds
                if seconds == nil { importDrafts[i].problem = "This file can’t be read as audio." }
                else if let seconds, seconds < 1 { importDrafts[i].problem = "This recording is empty." }
            }
        }
        return true
    }

    func confirmImport() {
        let items = importDrafts.filter { $0.problem == nil }.map { d in
            let title = d.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return ImportItem(title: title.isEmpty ? d.url.deletingPathExtension().lastPathComponent : title, date: d.date, seconds: d.seconds ?? 0, audio: d.url.path,
                              language: importLanguage == .english ? nil : importLanguage.id, project: project(id: importProject)?.id)
        }
        importDrafts = []
        ImportNotice.shared.askOnce()
        if !imports.add(items) {
            Task { notice = ("Another copy of Theseus is importing", "Import this recording there, or quit that copy and try again.") }   // after the sheet has gone
        }
    }

    /// Which project a recording on the list is going to, or its session is in.
    func project(of item: ImportItem) -> Project? {
        guard item.state == .finished, let dir = imports.folder(of: item) else { return project(id: item.project) }
        let path = SessionSummary.canonicalPath(dir)
        return library.first { $0.path == path }.flatMap { project(of: $0) }
    }

    // MARK: Opening

    /// Open in the list of imports.
    func openImport(_ item: ImportItem) {
        showsImports = false
        guard let dir = imports.folder(of: item), let s = SessionSummary.load(dir: dir) else {
            notice = ("Couldn’t open “\(item.title)”", "Its folder isn’t in the library any more.")
            return imports.remove(item.id)
        }
        open(s)
    }

    /// The notification was clicked: one recording opens, several show the list.
    private func openFromNotice(_ path: String?) {
        showWindow()
        if let path, let item = imports.item(at: path) { openImport(item) } else { showsImports = !imports.items.isEmpty }
    }

    func showWindow() {
        if !TestLaunch.isOn { NSApp.activate(ignoringOtherApps: true) }
        if let w = NSApp.windows.first(where: { $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized) }) {
            w.deminiaturize(nil)
            if !TestLaunch.isOn { w.makeKeyAndOrderFront(nil) }
        } else {
            // As a click on the Dock icon does. (An id for the window, to open it by, would lose the size people gave it.)
            let app = NSApplication.shared
            if app.delegate?.applicationShouldHandleReopen?(app, hasVisibleWindows: false) != false { _ = app.delegate?.applicationOpenUntitledFile?(app) }
        }
    }

    /// The last window was closed while recordings are being imported, so the app stays: what was being said is finished as
    /// if another session were opened, and the microphone goes off.
    func windowClosed() {
        showsImports = false
        if isListening || session.linesAddedHere > 0 { newSession() }
    }
}

/// The one notification when nothing is left to import. macOS shows it only when Theseus isn't in front.
@MainActor
final class ImportNotice: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ImportNotice()
    /// Called with the session's folder, or nil when it was about several recordings.
    var open: (String?) -> Void = { _ in }
    /// Test launches: what it said, instead of a notification for whoever is at the Mac.
    private(set) var told: [(title: String, text: String, path: String?)] = []

    /// Only a real app bundle has notifications.
    private var center: UNUserNotificationCenter? {
        TestLaunch.isOn || Bundle.main.bundleURL.pathExtension != "app" ? nil : .current()
    }

    /// Before the app has finished launching, so a click that starts Theseus arrives here too.
    func listen() { center?.delegate = self }

    func askOnce() { center?.requestAuthorization(options: [.alert, .sound]) { _, _ in } }

    func tell(_ ready: [ImportItem], _ stopped: [ImportItem]) {
        let (title, text) = Self.words(ready, stopped)
        let path = ready.count == 1 && stopped.isEmpty ? ready[0].folder.map { SessionSummary.canonicalPath(Session.root.appendingPathComponent($0)) } : nil
        told.append((title, text, path))
        let n = UNMutableNotificationContent()
        n.title = title
        n.body = text
        n.sound = .default
        if let path { n.userInfo = ["path": path] }
        center?.add(UNNotificationRequest(identifier: UUID().uuidString, content: n, trigger: nil))
    }

    static func words(_ ready: [ImportItem], _ stopped: [ImportItem]) -> (String, String) {
        let failed = stopped.isEmpty ? "" : stopped.count == 1 ? "“\(stopped[0].title)” stopped: \(stopped[0].problem ?? "")" : "\(stopped.count) others stopped."
        if ready.isEmpty { return (stopped.count == 1 ? "An import stopped" : "\(stopped.count) imports stopped", stopped.count == 1 ? failed : stopped[0].problem ?? "") }
        if ready.count == 1 { return ("“\(ready[0].title)” is ready", failed.isEmpty ? "Click to see the recap." : failed) }
        return ("\(ready.count) recordings are ready", failed.isEmpty ? ready.map(\.title).joined(separator: ", ") : failed)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let path = response.notification.request.content.userInfo["path"] as? String
        await MainActor.run { open(path) }
    }
}
