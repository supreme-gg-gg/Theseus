import AppKit

/// Which code this copy was built from, as `tools/build-label.sh` wrote it into Info.plist.
/// Copies of one version look alike otherwise, so the About window shows it.
enum BuildInfo {
    static var appName: String { string("CFBundleName") ?? "Theseus" }

    /// The lines under the version: branch, commit, build date. Empty for a build without the stamp.
    static var lines: [String] {
        var lines: [String] = []
        if let branch = string("TheseusBranch") { lines.append("Branch \(branch)") }
        if let commit = string("TheseusCommit") {
            let changed = Bundle.main.object(forInfoDictionaryKey: "TheseusUncommittedChanges") as? Bool ?? false
            lines.append("Commit \(commit)" + (changed ? ", with uncommitted changes" : ""))
        }
        if let stamp = string("TheseusBuildDate"), let date = try? Date(stamp, strategy: .iso8601) {
            lines.append("Built \(date.formatted(date: .abbreviated, time: .shortened))")
        }
        return lines
    }

    /// The system's About window, with those lines in it.
    @MainActor static func showAbout() {
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        let text = NSAttributedString(string: lines.joined(separator: "\n"), attributes: [
            .font: NSFont.preferredFont(forTextStyle: .subheadline),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: centred,
        ])
        NSApp.orderFrontStandardAboutPanel(options: [.credits: text])
    }

    private static func string(_ key: String) -> String? {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}
