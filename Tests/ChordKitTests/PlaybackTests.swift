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
