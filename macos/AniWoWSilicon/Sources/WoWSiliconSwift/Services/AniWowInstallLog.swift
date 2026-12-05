import Foundation

enum AniWowInstallLog {
    private static let lock = NSLock()

    static var fileURL: URL? {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("AniWoW", isDirectory: true)
            .appendingPathComponent("install.log", isDirectory: false)
    }

    static func write(_ stage: String, _ detail: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        guard let url = fileURL else { return }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let suffix = detail.map { ": \($0)" } ?? ""
            let line = "\(ISO8601DateFormatter().string(from: Date())) \(stage)\(suffix)\n"
            if FileManager.default.fileExists(atPath: url.path) {
                let handle = try FileHandle(forWritingTo: url)
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(line.utf8))
                try handle.close()
            } else {
                try Data(line.utf8).write(to: url, options: .atomic)
            }
        } catch {
            // Diagnostics must not interrupt installation.
        }
    }
}
