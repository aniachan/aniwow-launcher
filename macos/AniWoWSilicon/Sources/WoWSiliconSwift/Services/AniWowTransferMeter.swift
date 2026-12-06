import Foundation

/// Measures bytes written by curl, so resumed bytes count toward completion but not speed.
struct AniWowTransferMeter {
    private var lastBytes: Int64
    private var lastTime: TimeInterval
    private var smoothedSpeed: Double?
    let totalBytes: Int64

    init(initialBytes: Int64, totalBytes: Int64, now: TimeInterval) {
        lastBytes = max(0, initialBytes)
        lastTime = now
        self.totalBytes = max(0, totalBytes)
    }

    mutating func sample(receivedBytes: Int64, now: TimeInterval) -> AniWowTransferSample {
        let elapsed = now - lastTime
        if elapsed > 0 {
            let rate = Double(max(0, receivedBytes - lastBytes)) / elapsed
            smoothedSpeed = smoothedSpeed.map { $0 * 0.75 + rate * 0.25 } ?? rate
            lastBytes = receivedBytes
            lastTime = now
        }
        return AniWowTransferSample(
            receivedBytes: max(0, receivedBytes), totalBytes: totalBytes,
            bytesPerSecond: smoothedSpeed ?? 0
        )
    }
}

struct AniWowTransferSample: Sendable {
    let receivedBytes: Int64
    let totalBytes: Int64
    let bytesPerSecond: Double

    var fraction: Double {
        totalBytes > 0 ? min(1, Double(receivedBytes) / Double(totalBytes)) : 0
    }

    var remainingSeconds: TimeInterval? {
        guard totalBytes > 0, bytesPerSecond >= 1, bytesPerSecond.isFinite else { return nil }
        return Double(max(0, totalBytes - receivedBytes)) / bytesPerSecond
    }

    var summary: String {
        let speed = bytesPerSecond >= 1_000_000
            ? String(format: "%.1f MB/s", bytesPerSecond / 1_000_000)
            : String(format: "%.0f KB/s", bytesPerSecond / 1_000)
        let remaining: String
        if let seconds = remainingSeconds {
            let value = Int(min(seconds.rounded(.up), Double(Int.max / 2)))
            if value >= 3600 { remaining = "\(value / 3600)h \((value % 3600) / 60)m remaining" }
            else if value >= 60 { remaining = "\(value / 60)m \(value % 60)s remaining" }
            else { remaining = "\(value)s remaining" }
        } else {
            remaining = "Calculating time remaining…"
        }
        let received = ByteCountFormatter.string(fromByteCount: receivedBytes, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
        return "\(speed) · \(remaining) · \(received) / \(total)"
    }
}
