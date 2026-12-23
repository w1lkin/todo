@testable import TodoCore
import XCTest

final class FractionalPositionTests: XCTestCase {
    func testFirstPositionIsMiddle() {
        XCTAssertEqual(FractionalPosition.between(nil, nil), "V")
    }

    func testBetweenBounds() {
        let a = FractionalPosition.between(nil, "V")
        let b = FractionalPosition.between("V", nil)
        XCTAssertTrue(a < "V")
        XCTAssertTrue("V" < b)
    }

    func testAdjacentPositionsStillHaveRoom() {
        let mid = FractionalPosition.between("V", "W")
        XCTAssertTrue("V" < mid)
        XCTAssertTrue(mid < "W")
    }

    func testRepeatedInsertionAtFrontKeepsOrder() {
        var positions: [String] = [FractionalPosition.between(nil, nil)]
        for _ in 0..<50 {
            let next = FractionalPosition.between(nil, positions.first)
            positions.insert(next, at: 0)
        }
        XCTAssertEqual(positions, positions.sorted())
        XCTAssertEqual(Set(positions).count, positions.count)
    }

    func testRepeatedInsertionAtEndKeepsOrder() {
        var positions: [String] = [FractionalPosition.between(nil, nil)]
        for _ in 0..<50 {
            let next = FractionalPosition.between(positions.last, nil)
            positions.append(next)
        }
        XCTAssertEqual(positions, positions.sorted())
        XCTAssertEqual(Set(positions).count, positions.count)
    }

    func testRepeatedInsertionBetweenTwoPositions() {
        let lower = "V"
        var upper = FractionalPosition.between("V", nil)
        var inserted: [String] = []
        for _ in 0..<30 {
            let mid = FractionalPosition.between(lower, upper)
            XCTAssertTrue(lower < mid && mid < upper)
            inserted.append(mid)
            upper = mid
        }
        XCTAssertEqual(inserted, inserted.sorted(by: >))
        XCTAssertEqual(Set(inserted).count, inserted.count)
    }
}
