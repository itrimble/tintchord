import XCTest
@testable import ChordKit

final class TestDriver: DisplayDriver {
    var tables = ["B": Curves.linear(1024), "C": .linear(256), "D": .linear(512)]
    var writes: [String] = []
    var badRead: String?
    var badWrite: String?
    var failOnceAfterWriting = false
    var ignoreWrites = false

    func read(_ id: String) throws -> Curves {
        guard let table = tables[id], badRead != id else { throw DisplayError.unsupported }
        return table
    }

    func write(_ table: Curves, to id: String) throws {
        writes.append(id)
        if id == badWrite { throw DisplayError.rejected }
        if !ignoreWrites { tables[id] = table }
        if failOnceAfterWriting {
            failOnceAfterWriting = false
            throw DisplayError.rejected
        }
    }
}

final class CurvesTests: XCTestCase {
    let base = Curves.linear(1024)
    let cool = Adjustment(gain: RGB(0.89, 0.94, 1))
    let warm = Adjustment(gain: RGB(1, 0.91, 0.77))
    let driver = TestDriver()

    func testUnchangedReferenceNeverWritten() throws {
        let session = DisplaySession(driver: driver)
        try session.transition(to: ["A": .neutral, "B": cool])
        XCTAssertEqual(driver.writes, ["B"])
        XCTAssertTrue(session.stillOwnsChanges())
        XCTAssertEqual(try driver.read("B").red.last, Float(0.89))
        try session.transition(to: [:])
        XCTAssertEqual(try driver.read("B"), base)
        XCTAssertTrue(session.touched.isEmpty)
    }

    func testNoCompoundingAndRestoreNonlinearProfile() throws {
        let initial = try base.adjusted(Adjustment(brightness: 0.94, exponent: 1.12))
        driver.tables["B"] = initial
        let session = DisplaySession(driver: driver)
        try session.transition(to: ["B": cool])
        try session.transition(to: ["B": warm])
        try session.transition(to: ["B": warm])
        XCTAssertEqual(try driver.read("B"), try initial.adjusted(warm))
        XCTAssertEqual(driver.writes.count, 2)
        try session.restore(connected: ["B"])
        XCTAssertEqual(try driver.read("B"), initial)
    }

    func testPreviewRollbackToKeptMatchAcrossDisplays() throws {
        let session = DisplaySession(driver: driver)
        let previous = ["B": cool, "D": warm]
        try session.transition(to: previous)
        let accepted = driver.tables
        try session.transition(to: ["C": cool, "D": cool])
        try session.transition(to: previous)
        XCTAssertEqual(driver.tables, accepted)
    }

    func testPreflightDoesNotChangeEarlierDisplay() throws {
        let session = DisplaySession(driver: driver)
        driver.badRead = "C"
        XCTAssertThrowsError(try session.transition(to: ["B": warm, "C": cool]))
        XCTAssertTrue(driver.writes.isEmpty)
    }

    func testFailureRollsBackEarlierWrites() throws {
        let session = DisplaySession(driver: driver)
        try session.transition(to: ["B": cool])
        let accepted = driver.tables
        driver.badWrite = "C"
        XCTAssertThrowsError(try session.transition(to: ["B": warm, "C": cool]))
        XCTAssertEqual(driver.tables, accepted)
        XCTAssertEqual(session.touched, ["B"])
    }

    func testDriverFailureAfterWriteIsRecovered() throws {
        let session = DisplaySession(driver: driver)
        driver.failOnceAfterWriting = true
        XCTAssertThrowsError(try session.transition(to: ["B": cool]))
        XCTAssertEqual(driver.tables["B"], base)
    }

    func testReadbackRequired() {
        driver.ignoreWrites = true
        let session = DisplaySession(driver: driver)
        XCTAssertThrowsError(try session.transition(to: ["B": cool])) {
            XCTAssertEqual($0 as? DisplayError, .rejected)
        }
        XCTAssertTrue(session.touched.isEmpty)
    }

    func testForeignChangeIsLeftAlone() throws {
        let session = DisplaySession(driver: driver)
        try session.transition(to: ["B": cool, "C": warm])
        let foreign = try base.adjusted(Adjustment(brightness: 0.9))
        driver.tables["B"] = foreign
        XCTAssertFalse(session.stillOwnsChanges())
        XCTAssertThrowsError(try session.transition(to: [:]))
        XCTAssertEqual(try session.restore(connected: ["B", "C"]), ["B"])
        XCTAssertEqual(driver.tables["B"], foreign)
        XCTAssertEqual(driver.tables["C"], .linear(256))
        XCTAssertTrue(session.touched.isEmpty)
    }

    func testCrashAndDisconnectedDisplayRecovery() throws {
        var file = Data()
        let session = DisplaySession(driver: driver, save: { file = try JSONEncoder().encode($0) })
        let before = driver.tables
        try session.transition(to: ["B": cool, "C": warm])
        let entries = try JSONDecoder().decode(DisplaySession.Records.self, from: file)
        let relaunched = DisplaySession(driver: driver, records: entries)
        try relaunched.restore(connected: ["B"])
        XCTAssertEqual(relaunched.touched, ["C"])
        XCTAssertEqual(driver.tables["B"], before["B"])
        try relaunched.restore(connected: ["B", "C"])
        XCTAssertEqual(driver.tables, before)
    }

    func testCannotRecordBaseline() {
        let session = DisplaySession(driver: driver, save: { _ in throw DisplayError.journal })
        XCTAssertThrowsError(try session.transition(to: ["B": warm]))
        XCTAssertTrue(driver.writes.isEmpty)
    }

    func testInvalidAdjustmentAndCurves() {
        XCTAssertThrowsError(try base.adjusted(Adjustment(exponent: .infinity)))
        XCTAssertThrowsError(try base.adjusted(Adjustment(gain: RGB(.nan, 1, 1))))
        XCTAssertThrowsError(try base.adjusted(Adjustment(gain: RGB(1, 1, 1.01))))
        XCTAssertThrowsError(try base.adjusted(Adjustment(brightness: 0.01)))
        XCTAssertFalse(Curves([], [], []).valid)
        XCTAssertFalse(Curves([0, 0], [0, 1], [0, 1]).valid)
        XCTAssertFalse(Curves([0, 1], [0, 1], [0, .infinity]).valid)
    }

    func testSavedSetRequiresSameIDsAndUntouchedReference() {
        let profile = Profile(displays: ["A", "B"], reference: "A", adjustments: ["B": cool])
        XCTAssertTrue(profile.matches(["B", "A"]))
        XCTAssertFalse(profile.matches(["A", "C"]))
        XCTAssertFalse(profile.matches(["B"]))
        XCTAssertFalse(profile.matches(["A", "B", "D"]))
        XCTAssertFalse(Profile(displays: ["A", "B"], reference: "A", adjustments: ["A": cool]).matches(["A", "B"]))
        XCTAssertFalse(Profile(displays: ["A", "A"], reference: "A", adjustments: ["A": cool]).matches(["A", "A"]))
    }
}
