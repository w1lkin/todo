import CryptoKit
import Foundation

/// Sync key format: 16 random bytes encoded as 26 Crockford Base32 chars.
/// Wire protocol and Worker implementation live in `services/sync-worker/src/protocol.ts`.
public enum SyncCrypto {
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    private static let alphabetIndex: [Character: Int] = {
        var map: [Character: Int] = [:]
        for (i, ch) in alphabet.enumerated() { map[ch] = i }
        return map
    }()

    public static func randomBytes(_ count: Int) -> [UInt8] {
        var rng = SystemRandomNumberGenerator()
        return (0..<count).map { _ in UInt8.random(in: 0...255, using: &rng) }
    }

    public static func newKey() -> String {
        base32Encode(randomBytes(16))
    }

    /// Trims whitespace, uppercases, strips dashes, maps Crockford aliases (I/L→1, O→0).
    public static func normalizeKey(_ input: String) -> String? {
        var s = input.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        s = s.replacingOccurrences(of: "I", with: "1").replacingOccurrences(of: "L", with: "1")
        s = s.replacingOccurrences(of: "O", with: "0")
        guard s.count == 26 else { return nil }
        for ch in s where alphabetIndex[ch] == nil { return nil }
        return s
    }

    public static func base32Encode(_ bytes: [UInt8]) -> String {
        var bits = 0
        var value = 0
        var out = ""
        for b in bytes {
            value = (value << 8) | Int(b)
            bits += 8
            while bits >= 5 {
                out.append(alphabet[(value >> (bits - 5)) & 31])
                bits -= 5
            }
            value &= (1 << bits) - 1
        }
        if bits > 0 {
            out.append(alphabet[(value << (5 - bits)) & 31])
        }
        return out
    }

    public static func base32Decode(_ text: String) -> [UInt8]? {
        guard let s = normalizeKey(text) else { return nil }
        var bytes: [UInt8] = []
        var bits = 0
        var value = 0
        for ch in s {
            guard let idx = alphabetIndex[ch] else { return nil }
            value = (value << 5) | idx
            bits += 5
            if bits >= 8 {
                bytes.append(UInt8((value >> (bits - 8)) & 0xff))
                bits -= 8
            }
            value &= (1 << bits) - 1
        }
        // Canonical padding: leftover bits must be zero (26 chars => 2 leftover bits).
        if bits > 0 && value != 0 { return nil }
        return bytes
    }

    /// spaceId = lower(hex(SHA-256(16 raw key bytes)))[0..32]
    public static func spaceId(forKey key: String) -> String? {
        guard let bytes = base32Decode(key), bytes.count == 16 else { return nil }
        let digest = SHA256.hash(data: Data(bytes))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(32))
    }
}
