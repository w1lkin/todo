@testable import TodoCore
import XCTest

final class ListIconTests: XCTestCase {
    func testSplitExtractsLeadingEmojiSequence() {
        assertSplit("📁 工作", icon: "📁", name: "工作")
        assertSplit("📁工作", icon: "📁", name: "工作")
        assertSplit("👨‍👩‍👧 家庭", icon: "👨‍👩‍👧", name: "家庭")
        assertSplit("  ✅  完成  ", icon: "✅", name: "完成")
        assertSplit("📋\n清单", icon: "📋", name: "清单")
    }

    func testSplitKeepsPlainAndEmojiOnlyNames() {
        assertSplit("工作", icon: "", name: "工作")
        assertSplit("🎉", icon: "", name: "🎉")
        assertSplit("", icon: "", name: "")
    }

    private func assertSplit(_ raw: String, icon: String, name: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        let result = ListIcon.split(raw)
        XCTAssertEqual(result.icon, icon, file: file, line: line)
        XCTAssertEqual(result.name, name, file: file, line: line)
    }
}
