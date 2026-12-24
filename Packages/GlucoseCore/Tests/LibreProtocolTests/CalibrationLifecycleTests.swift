import XCTest
import GlucoseCore
@testable import LibreProtocol

/// How a sensor's calibration changes when fingersticks are added, deleted or re-paired.
final class CalibrationLifecycleTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_767_614_400)

    private func record(ageMinutes: Int = 2000) -> LibreSensorRecord {
        LibreSensorRecord(uid: LibreFixtures.uid, patchInfo: LibreFixtures.patchInfo, ageMinutes: ageMinutes,
                          maxLifeMinutes: 0, now: now)
    }

    func testCalibrationIsRefusedDuringWarmUp() {
        var warming = record(ageMinutes: 30)
        XCTAssertEqual(warming.addCalibration(referenceMgdL: 110, raw: 600, date: now), .warmingUp)
        XCTAssertFalse(warming.calibration.isCalibrated)
    }

    func testDeletedCalibrationFingerstickIsUndone() {
        var sensor = record()
        // 45 typed instead of 145: far from the sensor's 145, so it needs a second fingerstick first.
        guard case .needsConfirmation = sensor.addCalibration(referenceMgdL: 45, raw: 1232, date: now) else {
            return XCTFail("a fingerstick 100 mg/dL off waits for confirmation")
        }
        XCTAssertFalse(sensor.calibration.isCalibrated)

        guard case .applied(let id) = sensor.addCalibration(referenceMgdL: 150, raw: 1232, date: now) else {
            return XCTFail("a plausible fingerstick is used")
        }
        XCTAssertTrue(sensor.calibration.isCalibrated)
        XCTAssertTrue(sensor.removeCalibration(id: id))
        XCTAssertFalse(sensor.calibration.isCalibrated)
        XCTAssertFalse(sensor.removeCalibration(id: id), "already gone")
    }

    func testAnOutlierIsUsedOnceASecondFingerstickAgrees() {
        var sensor = record()
        guard case .needsConfirmation(let shown) = sensor.addCalibration(referenceMgdL: 60, raw: 1020, date: now) else {
            return XCTFail("60 against a sensor showing 120 waits for confirmation")
        }
        XCTAssertEqual(shown, 120, accuracy: 0.001)
        let second = sensor.addCalibration(referenceMgdL: 62, raw: 1020, date: now.addingTimeInterval(5 * 60))
        guard case .applied = second else { return XCTFail("two agreeing fingersticks are believed") }
        XCTAssertEqual(sensor.calibration.mgdL(fromRaw: 1020), 62, accuracy: 0.5)
    }

    func testBackdatedFingerstickDoesNotDropLaterOnes() {
        var sensor = record()
        sensor.addCalibration(referenceMgdL: 130, raw: 1020, date: now)
        sensor.addCalibration(referenceMgdL: 128, raw: 1010, date: now.addingTimeInterval(-2 * 60))
        XCTAssertEqual(sensor.calibration.pointCount, 2)
    }

    func testRePairingKeepsCalibrationAfterFourDays() {
        var first = record()
        sensorCalibrate(&first, reference: 105, raw: 1100)   // offset about -25
        let calibration = first.calibration
        let again = LibreSensorRecord.paired(uid: first.uid, patchInfo: first.patchInfo, ageMinutes: 2000 + 120 * 60,
                                             maxLifeMinutes: 0, now: now.addingTimeInterval(120 * 3600), previous: first)
        XCTAssertEqual(again.calibration, calibration, "re-pairing 120 hours later keeps slope and offset")
    }

    private func sensorCalibrate(_ sensor: inout LibreSensorRecord, reference: Double, raw: Double) {
        guard case .applied = sensor.addCalibration(referenceMgdL: reference, raw: raw, date: now) else {
            return XCTFail("calibration should apply")
        }
    }

    func testACalibrationOutsideTheFitWindowIsTooOld() {
        var sensor = record(ageMinutes: 9000)
        guard case .applied = sensor.addCalibration(referenceMgdL: 140, raw: 1200, date: now) else {
            return XCTFail("a plausible fingerstick is used")
        }
        let fiveDaysEarlier = now.addingTimeInterval(-5 * 86_400)
        XCTAssertEqual(sensor.addCalibration(referenceMgdL: 120, raw: 1000, date: fiveDaysEarlier), .tooOld)
        XCTAssertEqual(sensor.calibration.pointCount, 1, "the old point was never added")
    }

    func testRestoringABackupBringsBackTheCalibrationOfTheSameSensor() {
        var backedUp = record()
        sensorCalibrate(&backedUp, reference: 105, raw: 1100)
        // The saved pairing was lost and the same sensor paired again, without its calibration.
        var paired = LibreSensorRecord.paired(uid: backedUp.uid, patchInfo: backedUp.patchInfo, ageMinutes: 2100,
                                              maxLifeMinutes: 0, now: now.addingTimeInterval(3600), previous: nil)
        XCTAssertFalse(paired.calibration.isCalibrated)
        XCTAssertTrue(paired.adoptCalibration(from: backedUp))
        XCTAssertEqual(paired.calibration, backedUp.calibration, "exactly as it was in the backup")
        XCTAssertEqual(paired.calibrationPoints, backedUp.calibrationPoints)
        XCTAssertFalse(paired.adoptCalibration(from: backedUp), "restoring the same backup twice changes nothing")
    }

    func testRestoringKeepsAFingerstickAddedAfterPairingAgain() {
        var backedUp = record()
        sensorCalibrate(&backedUp, reference: 105, raw: 1100)
        var paired = LibreSensorRecord.paired(uid: backedUp.uid, patchInfo: backedUp.patchInfo, ageMinutes: 2000,
                                              maxLifeMinutes: 0, now: now, previous: nil)
        guard case .applied = paired.addCalibration(referenceMgdL: 112, raw: 1110, date: now.addingTimeInterval(600)) else {
            return XCTFail("calibration should apply")
        }
        XCTAssertTrue(paired.adoptCalibration(from: backedUp))
        XCTAssertEqual(paired.calibrationPoints.count, 2, "the new fingerstick and the one from the backup")
        XCTAssertEqual(paired.calibration.pointCount, 2)
    }

    func testABackupOfAnotherSensorLeavesTheCalibrationAlone() {
        var other = record()
        other.uid = other.uid.map { $0 ^ 0xFF }
        sensorCalibrate(&other, reference: 105, raw: 1100)
        var paired = record()
        XCTAssertFalse(paired.adoptCalibration(from: other))
        XCTAssertFalse(paired.calibration.isCalibrated)
    }

    func testAFingerstickAlreadyUsedAgainIsntCountedTwice() {
        var backedUp = record()
        sensorCalibrate(&backedUp, reference: 105, raw: 1100)
        var paired = LibreSensorRecord.paired(uid: backedUp.uid, patchInfo: backedUp.patchInfo, ageMinutes: 2000,
                                              maxLifeMinutes: 0, now: now, previous: nil)
        // The same fingerstick opened in the Logbook and saved again: a new point, same time and value.
        sensorCalibrate(&paired, reference: 105, raw: 1100)
        XCTAssertFalse(paired.adoptCalibration(from: backedUp))
        XCTAssertEqual(paired.calibrationPoints.count, 1)
    }
}
