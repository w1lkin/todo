@testable import TodoCore
import XCTest

final class SyncCryptoTests: XCTestCase {
    // Cross-platform test vector (also asserted in services/sync-worker/test/protocol.test.ts).
    private let vectorBytes: [UInt8] = [
        0x10, 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87,
        0x98, 0xa9, 0xba, 0xcb, 0xdc, 0xed, 0xfe, 0x0f
    ]
    private let vectorKey = "20GK4GTMCNV8F659QB5XSVFY1W"
    private let vectorSpaceId = "fe59c1e129ae2ab78126e2b0eca377d6"

    func testBase32RoundTripWithVector() {
        XCTAssertEqual(SyncCrypto.base32Encode(vectorBytes), vectorKey)
        XCTAssertEqual(SyncCrypto.base32Decode(vectorKey), vectorBytes)
    }

    func testBase32RejectsNonCanonicalPadding() {
        let raw = String(vectorKey.dropLast()) + "X"
        XCTAssertNil(SyncCrypto.base32Decode(raw))
        XCTAssertNil(SyncCrypto.base32Decode("short"))
        XCTAssertNil(SyncCrypto.base32Decode("20GK4GTMCNV8F659QB5XSVFY1*"))
    }

    func testNewKeyShape() {
        let key = SyncCrypto.newKey()
        XCTAssertEqual(key.count, 26)
        XCTAssertEqual(SyncCrypto.normalizeKey(key), key)
        let decoded = SyncCrypto.base32Decode(key)
        XCTAssertEqual(decoded?.count, 16)
        XCTAssertNotNil(SyncCrypto.spaceId(forKey: key))
        XCTAssertNotEqual(SyncCrypto.newKey(), key)
    }

    func testNormalizeKeyAliasesAndGrouping() {
        let dirty = " 20gk4-gtmcn-v8f65-9qb5x-svfyi-w "
        XCTAssertEqual(SyncCrypto.normalizeKey(dirty), vectorKey)
        XCTAssertEqual(SyncCrypto.normalizeKey("OOOOO-OOOOO-00000-00000-00000-0"), String(repeating: "0", count: 26))
        XCTAssertEqual(SyncCrypto.normalizeKey("ILLI1-11111-11111-11111-11111-1"), String(repeating: "1", count: 26))
        XCTAssertNil(SyncCrypto.normalizeKey("too-short"))
        XCTAssertNil(SyncCrypto.normalizeKey(""))
    }

    func testSpaceIdVector() {
        XCTAssertEqual(SyncCrypto.spaceId(forKey: vectorKey), vectorSpaceId)
        XCTAssertEqual(SyncCrypto.spaceId(forKey: vectorKey.lowercased()), vectorSpaceId)
        XCTAssertNil(SyncCrypto.spaceId(forKey: "not-a-key"))
        let spaceId = SyncCrypto.spaceId(forKey: vectorKey)
        XCTAssertEqual(spaceId?.count, 32)
    }

    func testHLCMonotonicWithinSameMillisecond() {
        var clock = HLCClock(deviceId: "devA")
        let a = clock.next(nowMs: 1000)
        let b = clock.next(nowMs: 1000)
        let c = clock.next(nowMs: 1000)
        XCTAssertEqual(a, "0000000001000.00000.devA")
        XCTAssertEqual(b, "0000000001000.00001.devA")
        XCTAssertEqual(c, "0000000001000.00002.devA")
        XCTAssertTrue(Stamp.isNewer(b, than: a))
        XCTAssertTrue(Stamp.isNewer(c, than: b))
    }

    func testHLCAbsorbsClockRollback() {
        var clock = HLCClock(deviceId: "devA")
        _ = clock.next(nowMs: 1000)
        let rolled = clock.next(nowMs: 500)
        XCTAssertEqual(rolled, "0000000001000.00001.devA")
        let jumped = clock.next(nowMs: 2000)
        XCTAssertEqual(jumped, "0000000002000.00000.devA")
    }

    func testHLCObserveRemoteThenTick() {
        var clock = HLCClock(deviceId: "devA")
        let remote = Stamp.format(ms: 5000, counter: 3, deviceId: "devB")
        clock.observe(remote)
        XCTAssertEqual(clock.next(nowMs: 1000), "0000000005000.00004.devA")
        // Observing an older stamp does not move the clock backwards.
        clock.observe(Stamp.format(ms: 4000, counter: 0, deviceId: "devC"))
        XCTAssertEqual(clock.next(nowMs: 1000), "0000000005000.00005.devA")
    }

    func testStampParsingAndOrdering() {
        let stamp = Stamp.format(ms: 1_767_000_000_000, counter: 7, deviceId: "devA")
        XCTAssertEqual(stamp, "1767000000000.00007.devA")
        XCTAssertEqual(Stamp.parseMs(stamp), 1_767_000_000_000)
        XCTAssertEqual(Stamp.parseCounter(stamp), 7)
        XCTAssertNil(Stamp.parseMs("1767000000000.0007.devA"))
        XCTAssertNil(Stamp.parseMs("1767000000000.00007."))
        XCTAssertNil(Stamp.parseMs("bogus"))

        // ms wins, then counter, then deviceId.
        XCTAssertTrue(Stamp.isNewer("0000000002000.00000.devA", than: "0000000001000.99999.devZ"))
        XCTAssertTrue(Stamp.isNewer("0000000001000.00001.devA", than: "0000000001000.00000.devZ"))
        XCTAssertTrue(Stamp.isNewer("0000000001000.00000.devB", than: "0000000001000.00000.devA"))
        XCTAssertFalse(Stamp.isNewer("0000000001000.00000.devA", than: "0000000001000.00000.devA"))
        XCTAssertTrue(Stamp.isNewer("0000000001000.00000.devA", than: nil))
    }
}
