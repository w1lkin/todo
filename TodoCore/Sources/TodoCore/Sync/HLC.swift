import Foundation

/// Hybrid Logical Clock stamp: `ms(13 digits).counter(5 digits).deviceId`.
/// Lexicographic order of the stamp (UTF-8 bytes) is the total order of writes.
public enum Stamp {
    public static func format(ms: Int64, counter: Int, deviceId: String) -> String {
        String(format: "%013lld.%05d.%@", ms, counter, deviceId)
    }

    private static func parseParts(_ stamp: String) -> (ms: Int64, counter: Int, device: String)? {
        let parts = stamp.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 13, parts[0].allSatisfy(\.isNumber),
              parts[1].count == 5, parts[1].allSatisfy(\.isNumber),
              let ms = Int64(parts[0]), let counter = Int(parts[1]) else { return nil }
        let device = String(parts[2])
        guard !device.isEmpty, device.count <= 64,
              device.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") })
        else { return nil }
        return (ms, counter, device)
    }

    public static func parseMs(_ stamp: String) -> Int64? {
        parseParts(stamp)?.ms
    }

    public static func parseCounter(_ stamp: String) -> Int? {
        parseParts(stamp)?.counter
    }

    /// True when `a` is newer than `b` (`nil` counts as oldest).
    public static func isNewer(_ a: String, than b: String?) -> Bool {
        guard let b else { return true }
        if a == b { return false }
        return a.utf8.lexicographicallyPrecedes(b.utf8) == false
    }
}

public struct HLCClock: Equatable, Sendable {
    public private(set) var lastMs: Int64
    public private(set) var counter: Int
    public let deviceId: String

    public init(deviceId: String, lastMs: Int64 = 0, counter: Int = 0) {
        self.deviceId = deviceId
        self.lastMs = lastMs
        self.counter = counter
    }

    public mutating func next(nowMs: Int64) -> String {
        if nowMs > lastMs {
            lastMs = nowMs
            counter = 0
        } else {
            counter += 1
            if counter > 99_999 {
                lastMs += 1
                counter = 0
            }
        }
        return Stamp.format(ms: lastMs, counter: counter, deviceId: deviceId)
    }

    /// Absorbs a remote stamp so the next local write sorts after it.
    public mutating func observe(_ stamp: String) {
        guard let remoteMs = Stamp.parseMs(stamp) else { return }
        let remoteCounter = Stamp.parseCounter(stamp) ?? 0
        if remoteMs > lastMs {
            lastMs = remoteMs
            counter = remoteCounter
        }
    }
}
