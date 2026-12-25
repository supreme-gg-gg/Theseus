import CoreTransferable
import Foundation
import UniformTypeIdentifiers

// Moving a session between the iPhone and the Mac: one `.theseus` file holding the whole session, sent with
// AirDrop (or any other way to send a file). Both apps write and read it with this code.

extension UTType {
    /// Declared in both apps' Info.plist, so AirDrop and Finder open `.theseus` files in Theseus.
    static let theseusSession = UTType(exportedAs: "app.theseus.session", conformingTo: .data)
}

/// A whole session as one JSON document: everything in its folder except summary.json, which is rebuilt.
struct SessionFile: Codable {
    static let formatName = "theseus-session"
    /// Raise it when an older app could no longer read the file correctly (a renamed field, a new enum case).
    static let currentVersion = 1
    static let fileExtension = "theseus"

    var format = SessionFile.formatName
    var version = SessionFile.currentVersion
    var meta: SessionMeta
    var lines: [TranscriptLine]
    var cards: [Card]
    var map: ArgumentMap
    /// Tokens and cost per model (usage.json).
    var usage: [String: Usage]
    /// The map's change log (map-edits.jsonl), as is.
    var mapEdits: String
    /// Reasoning notes (notes.json), dismissed ones included. Files from before they existed don't have it.
    var notes: [ReasoningNote]? = nil
    /// Claims left to check (claims.json). Files from before they existed don't have it.
    var claims: [ListedClaim]? = nil
    /// Its own checks (checks.json). Files from before it was kept don't have it.
    var checks: CheckHistory? = nil

    enum Problem: LocalizedError, Equatable {
        case notASession, newerVersion, damaged, empty, couldNotSave
        var errorDescription: String? {
            switch self {
            case .notASession: return "This file isn't a Theseus session."
            case .newerVersion: return "This session was shared from a newer version of Theseus. Update Theseus on this device, then open it again."
            case .damaged: return "This session file is damaged. Share it again from the other device."
            case .empty: return "This session has nothing in it yet."
            case .couldNotSave: return "The session couldn't be saved. Check that there is free space."
            }
        }
    }

    // MARK: Encode / decode

    func encoded() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = .sortedKeys
        return try e.encode(self)
    }

    static func decode(_ data: Data) throws -> SessionFile {
        struct Header: Decodable { var format: String; var version: Int }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        guard let h = try? d.decode(Header.self, from: data), h.format == formatName else { throw Problem.notASession }
        guard h.version <= currentVersion else { throw Problem.newerVersion }
        guard let f = try? d.decode(SessionFile.self, from: data) else { throw Problem.damaged }
        guard !f.lines.isEmpty else { throw Problem.empty }
        return f
    }
}

extension SessionFile {
    // MARK: Session folders

    /// A session folder as it is on disk. Sessions save as they go, so this is current for an open one too.
    init(dir: URL) throws {
        guard let meta = Files.readJSON(dir.appendingPathComponent("meta.json"), as: SessionMeta.self) else { throw Problem.notASession }
        self.meta = meta
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let text = (try? String(contentsOf: dir.appendingPathComponent("transcript.jsonl"), encoding: .utf8)) ?? ""
        lines = text.split(separator: "\n").compactMap { try? d.decode(TranscriptLine.self, from: Data($0.utf8)) }
        cards = Files.readJSON(dir.appendingPathComponent("cards.json"), as: [Card].self) ?? []
        map = Files.readJSON(dir.appendingPathComponent("map.json"), as: ArgumentMap.self) ?? ArgumentMap()
        usage = Files.readJSON(dir.appendingPathComponent("usage.json"), as: [String: Usage].self) ?? [:]
        mapEdits = (try? String(contentsOf: dir.appendingPathComponent("map-edits.jsonl"), encoding: .utf8)) ?? ""
        notes = Files.readJSON(dir.appendingPathComponent("notes.json"), as: [ReasoningNote].self)
        claims = Files.readJSON(dir.appendingPathComponent("claims.json"), as: [ListedClaim].self)
        checks = Files.readJSON(dir.appendingPathComponent("checks.json"), as: CheckHistory.self)
        guard !lines.isEmpty else { throw Problem.empty }
    }

    private func write(to dir: URL) -> Bool {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        let jsonl = lines.compactMap { try? e.encode($0) }.map { String(decoding: $0, as: UTF8.self) + "\n" }.joined()
        func put(_ text: String, _ name: String) -> Bool {
            (try? Data(text.utf8).write(to: dir.appendingPathComponent(name), options: .atomic)) != nil
        }
        let cost = usage.values.reduce(0) { $0 + $1.cost }
        let summary = SessionSummary.make(meta: meta, lines: lines, cards: cards, notes: notes ?? [], map: map, dir: dir, cost: cost)
        return put(jsonl, "transcript.jsonl") && put(mapEdits, "map-edits.jsonl")
            && Files.writeJSON(cards, to: dir.appendingPathComponent("cards.json"))
            && (notes.map { Files.writeJSON($0, to: dir.appendingPathComponent("notes.json")) } ?? true)
            && (claims.map { Files.writeJSON($0, to: dir.appendingPathComponent("claims.json")) } ?? true)
            && (checks.map { Files.writeJSON($0, to: dir.appendingPathComponent("checks.json")) } ?? true)
            && Files.writeJSON(map, to: dir.appendingPathComponent("map.json"))
            && Files.writeJSON(usage, to: dir.appendingPathComponent("usage.json"))
            && Files.writeJSON(meta, to: dir.appendingPathComponent("meta.json"))
            && Files.writeJSON(summary, to: dir.appendingPathComponent("summary.json"))
    }

    // MARK: Share

    /// Writes a session folder as `<title>.theseus` in a fresh temporary folder, ready for the share sheet.
    static func export(dir: URL) throws -> URL {
        let file = try SessionFile(dir: dir)
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("share-" + UUID().uuidString, isDirectory: true)
        let url = out.appendingPathComponent(file.fileName)
        do {
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            try file.encoded().write(to: url, options: .atomic)
        } catch { throw Problem.couldNotSave }
        return url
    }

    /// The session's title as a file name.
    var fileName: String {
        Self.fileName(SessionSummary.displayTitle(title: meta.title, centralQuestion: map.centralQuestion)) + "." + Self.fileExtension
    }

    static func fileName(_ title: String) -> String {
        let clean = title.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|").union(.controlCharacters).union(.newlines))
            .joined(separator: " ").split(separator: " ").joined(separator: " ")
        let short = String(clean.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return short.isEmpty ? "Theseus session" : short
    }

    // MARK: Receive

    enum Outcome {
        /// New on this device.
        case added
        /// The copy here was brought up to date, or already was.
        case updated
        /// Both copies were continued separately, so this one was saved next to the one here.
        case separate
    }

    /// Saves a received session into the library and returns its folder. A session that comes back keeps its
    /// identity: if one copy continues the other, the two become one again; otherwise both are kept.
    @MainActor
    func install(in library: URL? = nil) throws -> (dir: URL, outcome: Outcome) {
        let root = library ?? Session.root
        var file = self
        var outcome = Outcome.added
        var dir = root.appendingPathComponent(meta.id, isDirectory: true)
        // The id becomes a folder name and comes from a file: never let it point outside the library.
        let safe = !meta.id.isEmpty && !meta.id.hasPrefix(".") && !meta.id.contains("/") && meta.id.count < 100
        if !safe || FileManager.default.fileExists(atPath: dir.path) {
            if safe, let here = try? SessionFile(dir: dir), here.meta.id == meta.id, let one = Self.combined(here, self) {
                file = one
                outcome = .updated
            } else {
                if safe {
                    outcome = .separate
                    file.meta.title = SessionSummary.displayTitle(title: meta.title, centralQuestion: map.centralQuestion) + " (other device)"
                }
                file.meta.id = Session.newSessionId()
                dir = root.appendingPathComponent(file.meta.id, isDirectory: true)
            }
        }
        // An open copy would otherwise write its older state over this one.
        Session.abandonOpen(at: dir)
        guard file.write(to: dir) else { throw Problem.couldNotSave }
        return (dir, outcome)
    }

    /// Two copies of one session as one, or nil when each has lines the other lacks. The copy that went on longer
    /// wins (same length: the one whose map was worked on more); nothing only the other one has is lost.
    /// `a` is the copy on this device.
    static func combined(_ a: SessionFile, _ b: SessionFile) -> SessionFile? {
        let same = zip(a.lines, b.lines).allSatisfy {
            $0.n == $1.n && $0.text == $1.text && $0.speaker == $1.speaker && abs($0.at.timeIntervalSince($1.at)) < 2
        }
        guard same else { return nil }
        let bIsLater = a.lines.count != b.lines.count ? b.lines.count > a.lines.count : b.mapEditCount > a.mapEditCount
        var out = bIsLater ? b : a
        let other = bIsLater ? a : b
        // A check that was still running when the session was shared landed on one side only.
        let have = Set(out.cards.map(\.id))
        let missing = other.cards.filter { !have.contains($0.id) }
        if !missing.isEmpty { out.cards = (out.cards + missing).sorted { $0.createdAt < $1.createdAt } }
        if let theirs = other.notes {
            var notes = out.notes ?? []
            let known = Set(notes.map(\.id))
            let gone = Set(theirs.filter(\.dismissed).map(\.id))   // dismissed on either device stays dismissed
            for i in notes.indices where gone.contains(notes[i].id) { notes[i].dismissed = true }
            out.notes = (notes + theirs.filter { !known.contains($0.id) }).sorted { $0.createdAt < $1.createdAt }
        }
        if let theirs = other.checks {
            var checks = out.checks ?? CheckHistory()
            checks.own = Set(checks.own + theirs.own).sorted()
            checks.noCard = Array((theirs.noCard.filter { !checks.noCard.contains($0) } + checks.noCard).suffix(CheckHistory.maxNoCard))
            out.checks = checks
        }
        out.usage.merge(other.usage) { $0.cost >= $1.cost ? $0 : $1 }
        if SessionSummary.isAutoTitle(out.meta.title) { out.meta.title = other.meta.title }
        if out.meta.outline.isEmpty { out.meta.outline = other.meta.outline }
        if let names = other.meta.speakerNames {
            out.meta.speakerNames = (out.meta.speakerNames ?? [:]).merging(names) { mine, _ in mine }
        }
        out.meta.project = a.meta.project   // projects aren't shared, so the other device's says nothing about it
        return out
    }

    private var mapEditCount: Int { mapEdits.split(separator: "\n").count }
}

/// What the iPhone's share sheet sends: the file is written only once a destination is picked.
struct SharedSession: Transferable {
    var dir: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .theseusSession) { SentTransferredFile(try SessionFile.export(dir: $0.dir)) }
    }
}
