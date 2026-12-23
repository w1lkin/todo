import Foundation

public enum TagParser {
    public static func tags(in text: String) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        var token = ""
        var inTag = false
        var previous: Character = " "

        func flush() {
            if inTag && !token.isEmpty {
                let name = token.lowercased()
                if seen.insert(name).inserted { result.append(name) }
            }
            token = ""
            inTag = false
        }

        for ch in text {
            if ch == "#" {
                flush()
                if !isTagChar(previous) { inTag = true }
            } else if inTag && isTagChar(ch) {
                token.append(ch)
            } else {
                flush()
            }
            previous = ch
        }
        flush()
        return result
    }

    private static func isTagChar(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_"
    }
}
