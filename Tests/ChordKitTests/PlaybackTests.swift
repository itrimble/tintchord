import XCTest
@testable import ChordKit

final class PlaybackTests: XCTestCase {
    let driver = TestDriver()
    let connected: Set<String> = ["A", "B"]
    let first = Profile(displays: ["A", "B"], reference: "A", adjustments: ["B": Adjustment(brightness: 0.91)])
    let second = Profile(displays: ["A", "B"], reference: "A", adjustments: ["B": Adjustment(brightness: 0.78)])

    func testTimeoutWithoutSaving() throws {
        let player = Playback(session: DisplaySession(driver: driver), connected: connected) { _ in XCTFail() }
        let original = driver.tables
        try player.begin(first, now: 10)
        XCTAssertNotEqual(driver.tables, original)
        XCTAssertEqual(player.remaining(at: 10), 30)
        try player.expireIfNeeded(now: 39.9)
        XCTAssertEqual(player.remaining(at: 39.9), 1)
        try player.expireIfNeeded(now: 40)
        XCTAssertEqual(driver.tables, original)
        XCTAssertFalse(player.hasControl)
    }

    func testKeepRejectsExpiredPreviewEvenBeforeNextTimerTick() throws {
        let player = Playback(session: DisplaySession(driver: driver), connected: connected) { _ in XCTFail() }
        let original = driver.tables
        try player.begin(first, now: 5)
        XCTAssertThrowsError(try player.keep(now: 35.01))
        XCTAssertEqual(driver.tables, original)
    }

    func testPauseResumeAndCompareThenKeep() throws {
        var saved: Profile?
        let player = Playback(session: DisplaySession(driver: driver), connected: connected) { saved = $0 }
        let original = driver.tables
        try player.begin(first, now: 10)
        let modified = driver.tables
        try player.compare()
        XCTAssertEqual(driver.tables, original)
        try player.keep(now: 22)
        XCTAssertEqual(driver.tables, modified)
        XCTAssertEqual(saved, first)
        try player.begin(second, now: 30)
        try player.cancel()
        XCTAssertEqual(driver.tables, modified)
        try player.stop(connected: connected)
        XCTAssertEqual(driver.tables, original)
        try player.resume(first)
        XCTAssertEqual(driver.tables, modified)
    }

    func testOriginalComparisonDetectsAnExternalChangeBeforeShowingOrKeeping() throws {
        let session = DisplaySession(driver: driver)
        let player = Playback(session: session, connected: connected) { _ in XCTFail("Unexpected save") }
        let original = try driver.read("B")
        try player.begin(second, now: 0)
        try player.compare()
        XCTAssertEqual(try driver.read("B"), original)
        let external = try original.adjusted(Adjustment(brightness: 0.90))
        driver.tables["B"] = external
        let writes = driver.writes
        XCTAssertFalse(player.intact)
        XCTAssertThrowsError(try player.compare()) { XCTAssertEqual($0 as? DisplayError, .conflict) }
        XCTAssertThrowsError(try player.keep(now: 16)) { XCTAssertEqual($0 as? DisplayError, .conflict) }
        XCTAssertThrowsError(try player.stop(connected: connected)) { XCTAssertEqual($0 as? DisplayError, .conflict) }
        XCTAssertEqual(driver.writes, writes)
        XCTAssertEqual(try driver.read("B"), external)
        XCTAssertTrue(session.touched.isEmpty)
    }

    func testTimeoutDoesNotRebaseAnOmittedTargetFromAKeptMatch() throws {
        let session = DisplaySession(driver: driver)
        let screens: Set<String> = ["A", "B", "C"]
        let player = Playback(session: session, connected: screens) { _ in }
        let old = Profile(displays: Array(screens), reference: "A", adjustments: first.adjustments)
        let new = Profile(displays: Array(screens), reference: "A", adjustments: ["C": Adjustment(brightness: 0.80)])
        let initial = driver.tables
        try player.resume(old)
        try player.begin(new, now: 0)
        let external = try XCTUnwrap(initial["B"]).adjusted(Adjustment(brightness: 0.93))
        driver.tables["B"] = external
        XCTAssertThrowsError(try player.expireIfNeeded(now: 31)) { XCTAssertEqual($0 as? DisplayError, .conflict) }
        XCTAssertEqual(try driver.read("B"), external)
        XCTAssertEqual(driver.tables["C"], initial["C"])
        XCTAssertFalse(player.hasControl)
        XCTAssertTrue(session.touched.isEmpty)
    }

    func testCommittingANewTargetReleasesOnlyTheFormerTarget() throws {
        let session = DisplaySession(driver: driver)
        let screens: Set<String> = ["A", "B", "C"]
        let player = Playback(session: session, connected: screens) { _ in }
        try player.resume(Profile(displays: Array(screens), reference: "A", adjustments: first.adjustments))
        let next = Profile(displays: Array(screens), reference: "A", adjustments: ["C": Adjustment(brightness: 0.80)])
        try player.begin(next, now: 0)
        try player.compare()
        XCTAssertEqual(session.touched, ["B", "C"])
        try player.keep(now: 2)
        XCTAssertEqual(session.touched, ["C"])
        XCTAssertEqual(player.active, next)
        driver.tables["B"] = try driver.read("B").adjusted(Adjustment(brightness: 0.89))
        XCTAssertTrue(player.intact)
    }

    func testDisconnectRetainsRecoveryForOnlyAbsentScreens() throws {
        let player = Playback(session: DisplaySession(driver: driver), connected: connected) { _ in }
        let original = driver.tables
        try player.begin(first, now: 0)
        try player.stop(connected: ["A", "C"])
        XCTAssertFalse(player.hasControl)
        XCTAssertThrowsError(try player.resume(first))
        let other = Profile(displays: ["A", "C"], reference: "A", adjustments: ["C": Adjustment(brightness: 0.86)])
        try player.resume(other)
        XCTAssertNotEqual(driver.tables["C"], original["C"])
        try player.stop(connected: ["A", "B", "C"])
        XCTAssertEqual(driver.tables, original)
    }

    func testInterruptedSaveCancels() throws {
        let player = Playback(session: DisplaySession(driver: driver), connected: connected) { _ in throw DisplayError.journal }
        let original = driver.tables
        try player.begin(first, now: 10)
        XCTAssertThrowsError(try player.keep(now: 11))
        XCTAssertEqual(driver.tables, original)
        XCTAssertFalse(player.hasControl)
    }

    func testFileRoundTripUsesPrivatePermissions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = LocalFiles(folder: dir)
        try files.write(first, file: "Match")
        XCTAssertEqual(try files.load(Profile.self, file: "Match"), first)
        let attrs = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent("Match").path)
        XCTAssertEqual(attrs[.posixPermissions] as? Int, 0o600)
        try files.remove("Match")
        XCTAssertNil(try files.load(Profile.self, file: "Match"))
    }
}
