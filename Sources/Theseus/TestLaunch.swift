import AppKit

/// How the app behaves when a script runs it (`--record-frames`): it stays in the background, never offers to reopen
/// windows, quits cleanly on SIGTERM, and writes a crash to `crash.txt` in the frames folder instead of leaving macOS
/// to show "Theseus quit unexpectedly" to whoever is using the Mac. A normal launch is not affected.
enum TestLaunch {
    static let framesDir: URL? = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--record-frames"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1])
    }()
    static var isOn: Bool { framesDir != nil }

    nonisolated(unsafe) private static var crashFile: Int32 = 2
    nonisolated(unsafe) private static var terminate: DispatchSourceSignal?

    /// Before the app starts.
    static func prepare() {
        guard let dir = framesDir else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // As if passed on the command line, so it is never saved.
        var domain = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        domain["ApplePersistenceIgnoreState"] = true
        UserDefaults.standard.setVolatileDomain(domain, forName: UserDefaults.argumentDomain)

        unlink(dir.appendingPathComponent("crash.txt").path)
        crashPath = strdup(dir.appendingPathComponent("crash.txt").path)
        NSSetUncaughtExceptionHandler { e in
            TestLaunch.openCrashFile()
            let text = "\(e.name.rawValue): \(e.reason ?? "")\n" + e.callStackSymbols.joined(separator: "\n") + "\n"
            _ = text.withCString { write(TestLaunch.crashFile, $0, strlen($0)) }
            _exit(70)
        }
        for s in [SIGTRAP, SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE] {
            signal(s) { _ in
                TestLaunch.openCrashFile()
                var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 64)
                backtrace_symbols_fd(&frames, backtrace(&frames, 64), TestLaunch.crashFile)
                _exit(70)
            }
        }
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        source.setEventHandler {
            DispatchQueue.main.async { NSApp.terminate(nil) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 5) { _exit(71) }   // the main thread is stuck
        }
        source.resume()
        terminate = source
    }

    nonisolated(unsafe) private static var crashPath: UnsafeMutablePointer<CChar>?
    private static func openCrashFile() {
        guard let crashPath else { return }
        let fd = open(crashPath, O_WRONLY | O_CREAT | O_APPEND, 0o644)
        if fd >= 0 { crashFile = fd }
    }
}
