@testable import TodoCore
import XCTest

final class TagParserTests: XCTestCase {
    func testParsesMultipleTagsInOrderDeduplicated() {
        XCTAssertEqual(TagParser.tags(in: "买 #牛奶 和 #水果，再买 #牛奶"), ["牛奶", "水果"])
    }

    func testIgnoresHashInsideWord() {
        XCTAssertEqual(TagParser.tags(in: "C#开发 和 foo#bar"), [])
    }

    func testSupportsUnderscoreNumbersAndLatinLowercased() {
        XCTAssertEqual(TagParser.tags(in: "#Work_1 #APIv2"), ["work_1", "apiv2"])
    }

    func testStopsAtPunctuation() {
        XCTAssertEqual(TagParser.tags(in: "#今日, #重要！"), ["今日", "重要"])
    }
}
