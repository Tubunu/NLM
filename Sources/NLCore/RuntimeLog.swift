import Foundation
import OSLog

final class RuntimeLog: @unchecked Sendable {
    static let shared = RuntimeLog()

    private let lock = NSLock()
    private let osLogger = Logger(subsystem: "com.personal.nlmusic", category: "runtime")
    private var entries: [String] = []
    private let maxEntries = 300

    private let safeModeKey = "nl.startup_incomplete_count"

    private init() {}

    func info(_ message: String) { record(level: "INFO", message: message) }
    func safe(_ message: String) { record(level: "SAFE", message: message) }
    func audio(_ message: String) { record(level: "AUDIO", message: message) }
    func error(_ message: String) { record(level: "ERROR", message: message) }

    private func record(level: String, message: String) {
        let clean = Self.redact(message)
        let ts = ISO8601DateFormatter().string(from: Date())
        let line = "[\(ts)] [\(level)] \(clean)"
        osLogger.log("\(line, privacy: .public)")

        lock.lock()
        entries.append(line)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        lock.unlock()
    }

    func snapshotText() -> String {
        lock.lock()
        let copy = entries
        lock.unlock()
        let header = "NLmusic 全局脱敏运行日志 · iOS 26/27 · 3.4 (7)\n==========================================\n"
        return header + copy.joined(separator: "\n")
    }

    func clear() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }

    static func redact(_ raw: String) -> String {
        var s = raw
        let patterns = [
            ("(?i)(bearer\\s+)[A-Za-z0-9\\-._~+/]+=*", "$1[已隐藏]"),
            ("(?i)(cookie\\s*[:=]\\s*)[^;\\n]+", "$1[已隐藏]"),
            ("(?i)(token|password|secret|p)=[^&\\s]+", "$1=[已隐藏]"),
            ("/var/mobile/Containers/[^\\s]+", "[沙盒路径已脱敏]")
        ]
        for (pat, rep) in patterns {
            if let rx = try? NSRegularExpression(pattern: pat) {
                let range = NSRange(s.startIndex..<s.endIndex, in: s)
                s = rx.stringByReplacingMatches(in: s, range: range, withTemplate: rep)
            }
        }
        return s
    }

    // Safe-boot crash protection (mirrors original app_startup_safe_mode_v2)
    func beginStartupWatchdog() -> Bool {
        let d = UserDefaults.standard
        let count = d.integer(forKey: safeModeKey)
        d.set(count + 1, forKey: safeModeKey)
        return count >= 2
    }

    func markStartupHealthy() {
        UserDefaults.standard.set(0, forKey: safeModeKey)
    }

    func resetSafeBootLock() {
        UserDefaults.standard.set(0, forKey: safeModeKey)
        safe("已解除安全启动保护锁")
    }
}
