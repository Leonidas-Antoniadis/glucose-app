import XCTest
@testable import GlucoseCore

/// When the automatic backup runs and which of its files stay in the folder.
final class AutoBackupPlanTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)
    private let day: TimeInterval = 86_400

    func testTheFirstBackupRunsRightAway() {
        XCTAssertEqual(AutoBackupPlan.due(lastBackup: nil, lastBuild: nil, currentBuild: "0.5.0 (1)",
                                          lastFailure: nil, now: now), .first)
    }

    func testABackupRunsRightAfterAnUpdate() {
        let hourAgo = now.addingTimeInterval(-3600)
        XCTAssertEqual(AutoBackupPlan.due(lastBackup: hourAgo, lastBuild: "0.5.0 (202612241500)",
                                          currentBuild: "0.5.0 (202612261100)", lastFailure: nil, now: now), .appUpdated)
    }

    func testThenOnceAWeek() {
        func due(after days: Double) -> AutoBackupPlan.Reason? {
            AutoBackupPlan.due(lastBackup: now.addingTimeInterval(-days * day), lastBuild: "b", currentBuild: "b",
                               lastFailure: nil, now: now)
        }
        XCTAssertNil(due(after: 0))
        XCTAssertNil(due(after: 6.9))
        XCTAssertEqual(due(after: 7), .weekly)
        XCTAssertEqual(due(after: 30), .weekly)
    }

    func testAFailedTryWaitsAnHourBeforeTheNext() {
        func due(minutesAfterFailure minutes: Double) -> AutoBackupPlan.Reason? {
            AutoBackupPlan.due(lastBackup: now.addingTimeInterval(-10 * day), lastBuild: "b", currentBuild: "b",
                               lastFailure: now.addingTimeInterval(-minutes * 60), now: now)
        }
        XCTAssertNil(due(minutesAfterFailure: 1))
        XCTAssertNil(due(minutesAfterFailure: 59))
        XCTAssertEqual(due(minutesAfterFailure: 60), .weekly)
    }

    func testAClockSetBackDoesntStopBackups() {
        XCTAssertEqual(AutoBackupPlan.due(lastBackup: now.addingTimeInterval(30 * day), lastBuild: "b", currentBuild: "b",
                                          lastFailure: nil, now: now), .weekly)
    }

    func testFileNamesSortByDate() {
        let utc = TimeZone(identifier: "UTC")!
        let name = AutoBackupPlan.fileName(at: Date(timeIntervalSince1970: 1_798_150_860), timeZone: utc)
        XCTAssertEqual(name, "Glucose auto backup 2026-12-24 22-21.glucosebackup")
        XCTAssertLessThan(AutoBackupPlan.fileName(at: now, timeZone: utc),
                          AutoBackupPlan.fileName(at: now.addingTimeInterval(7 * day), timeZone: utc))
    }

    func testOnlyTheNewestEightAutomaticBackupsStay() {
        let utc = TimeZone(identifier: "UTC")!
        let weekly = (0..<11).map { AutoBackupPlan.fileName(at: now.addingTimeInterval(Double($0) * 7 * day), timeZone: utc) }
        let others = ["Glucose backup 2026-01-02.glucosebackup", "notes.txt", "Glucose auto backup.txt"]
        let deleted = AutoBackupPlan.filesToDelete(in: (weekly + others).shuffled())
        XCTAssertEqual(deleted, Array(weekly.prefix(3)), "the three oldest automatic ones, nothing else")
    }

    func testABackupNotDownloadedFromICloudCountsByItsName() {
        let utc = TimeZone(identifier: "UTC")!
        let names = (0..<9).map { AutoBackupPlan.fileName(at: now.addingTimeInterval(Double($0) * 7 * day), timeZone: utc) }
        let listed = ["." + names[0] + ".icloud"] + names.dropFirst()
        XCTAssertEqual(AutoBackupPlan.filesToDelete(in: listed), ["." + names[0] + ".icloud"])
    }

    func testNothingIsDeletedUntilThereAreMoreThanEight() {
        let utc = TimeZone(identifier: "UTC")!
        let names = (0..<8).map { AutoBackupPlan.fileName(at: now.addingTimeInterval(Double($0) * day), timeZone: utc) }
        XCTAssertEqual(AutoBackupPlan.filesToDelete(in: names), [])
    }
}
