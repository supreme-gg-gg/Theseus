import Foundation

/// Where a session's recorded audio is kept (podcast mode, Mac only): `audio/take-01.caf`, `take-02.caf`, … in its
/// folder. Each stretch between Record and Pause is one take. The folder is the only record of them, so there is no
/// list that a crash could leave out of step with the files. It is never part of a shared `.theseus` file.
enum EpisodeAudio {
    static func folder(in session: URL) -> URL { session.appendingPathComponent("audio", isDirectory: true) }

    /// The takes in the order they were recorded.
    static func takes(in session: URL) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(in: session), includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "caf" && number($0) != nil }.sorted { number($0)! < number($1)! }
    }

    static func exists(in session: URL) -> Bool { !takes(in: session).isEmpty }

    static func nextTake(in session: URL) -> URL {
        let n = (takes(in: session).last.flatMap(number) ?? 0) + 1
        return folder(in: session).appendingPathComponent(String(format: "take-%02d.caf", n))
    }

    private static func number(_ url: URL) -> Int? {
        let name = url.deletingPathExtension().lastPathComponent
        return name.hasPrefix("take-") ? Int(name.dropFirst("take-".count)) : nil
    }
}
