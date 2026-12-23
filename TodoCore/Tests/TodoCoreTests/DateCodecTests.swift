@testable import TodoCore
import XCTest

final class DateCodecTests: XCTestCase {
    func testRoundTripDay() throws {
        let date = try XCTUnwrap(DateCodec.calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 15, minute: 30)))
        XCTAssertEqual(DateCodec.day(date), "2026-12-22")
        let parsed = try XCTUnwrap(DateCodec.date(fromDay: "2026-12-22"))
        XCTAssertEqual(DateCodec.day(parsed), "2026-12-22")
    }

    func testRoundTripStamp() throws {
        let date = try XCTUnwrap(DateCodec.calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 9, minute: 5, second: 7)))
        let parsed = try XCTUnwrap(DateCodec.date(fromStamp: DateCodec.stamp(date)))
        XCTAssertEqual(parsed.timeIntervalSince1970, date.timeIntervalSince1970, accuracy: 0.01)
    }

    func testEmptyInputs() {
        XCTAssertNil(DateCodec.date(fromDay: nil))
        XCTAssertNil(DateCodec.date(fromDay: ""))
        XCTAssertNil(DateCodec.date(fromStamp: nil))
        XCTAssertNil(DateCodec.date(fromStamp: ""))
    }
}
