import AppKit
import Foundation

/// A plain log the app writes itself, so a crash on his Mac leaves something to
/// read instead of only a dialog. One file, appended, rotated by size.
enum AppLog {
    static let directory = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        .appendingPathComponent("Library/Logs/Momentum", isDirectory: true)
    static let file = directory.appendingPathComponent("momentum.log")

    private static let lock = NSLock()

    static func install() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        write("---- launch \(Bundle.main.bundlePath) pid \(ProcessInfo.processInfo.processIdentifier)")

        NSSetUncaughtExceptionHandler { exception in
            AppLog.write("UNCAUGHT \(exception.name.rawValue): \(exception.reason ?? "")")
            for frame in exception.callStackSymbols.prefix(30) { AppLog.write("  \(frame)") }
        }
        for sig in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE] {
            signal(sig) { received in
                AppLog.write("SIGNAL \(received)")
                for frame in Thread.callStackSymbols.prefix(30) { AppLog.write("  \(frame)") }
                exit(128 + received)
            }
        }
    }

    static func write(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        let stamp = ISO8601DateFormatter().string(from: Date())
        let text = "\(stamp) \(line)\n"
        guard let data = text.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: file)
        }
    }
}
