import Foundation

public enum FractionalPosition {
    private static let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
    private static let radix = alphabet.count

    public static func between(_ lower: String?, _ upper: String?) -> String {
        let a = (lower ?? "").map(digit)
        let b = upper.map { $0.map(digit) }
        return midpoint(a, b)
    }

    private static func digit(_ c: Character) -> Int {
        alphabet.firstIndex(of: c) ?? 0
    }

    private static func midpoint(_ a: [Int], _ b: [Int]?) -> String {
        var result = ""
        var i = 0
        while true {
            let da = i < a.count ? a[i] : 0
            let db = (b != nil && i < b!.count) ? b![i] : radix
            if da == db {
                result.append(alphabet[da])
                i += 1
                continue
            }
            if db - da >= 2 {
                result.append(alphabet[(da + db) / 2])
                return result
            }
            result.append(alphabet[da])
            let tail = i + 1 < a.count ? Array(a[(i + 1)...]) : []
            return result + openMidpoint(tail)
        }
    }

    private static func openMidpoint(_ a: [Int]) -> String {
        var result = ""
        var i = 0
        while true {
            let da = i < a.count ? a[i] : 0
            if da < radix - 1 {
                result.append(alphabet[(da + radix) / 2])
                return result
            }
            result.append(alphabet[da])
            i += 1
        }
    }
}
