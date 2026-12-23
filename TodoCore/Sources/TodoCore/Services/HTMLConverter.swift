import Foundation

public enum HTMLConverter {
    public static func plainText(fromHTML html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)</(p|div|li|h[1-6])>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?i)<a[^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>", with: "$2 ($1)", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = decodeEntities(s)
        s = s.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeEntities(_ s: String) -> String {
        var r = s
        for (k, v) in ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'"] {
            r = r.replacingOccurrences(of: k, with: v)
        }
        guard let regex = try? NSRegularExpression(pattern: "&#(\\d+);|&#x([0-9A-Fa-f]+);") else { return r }
        let ns = r as NSString
        var offset = 0
        for m in regex.matches(in: r, range: NSRange(location: 0, length: ns.length)) {
            let dec = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : nil
            let hex = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : nil
            guard let value = dec.flatMap(Int.init) ?? hex.flatMap({ Int($0, radix: 16) }),
                  let scalar = UnicodeScalar(value) else { continue }
            let replacement = String(scalar)
            let range = NSRange(location: m.range.location + offset, length: m.range.length)
            r = (r as NSString).replacingCharacters(in: range, with: replacement)
            offset += replacement.utf16.count - m.range.length
        }
        return r
    }
}
