import XCTest
@testable import GlucoseCore

/// The volume the widgets and the Lock Screen card show next to the value.
final class VolumeLevelTests: XCTestCase {
    func testVolumeShowsAsAWholePercentAndOnlyMutedShowsZero() {
        // The volume buttons move in 16 steps.
        XCTAssertEqual(VolumeLevel.percent(0), 0)
        XCTAssertEqual(VolumeLevel.percent(1.0 / 16), 6)
        XCTAssertEqual(VolumeLevel.percent(0.5), 50)
        XCTAssertEqual(VolumeLevel.percent(15.0 / 16), 94)
        XCTAssertEqual(VolumeLevel.percent(1), 100)
        // Control Center's slider goes lower than one step: still a sound, so never shown as muted.
        XCTAssertEqual(VolumeLevel.percent(0.004), 1)
        // Out of range or not a number.
        XCTAssertEqual(VolumeLevel.percent(-0.1), 0)
        XCTAssertEqual(VolumeLevel.percent(1.2), 100)
        XCTAssertNil(VolumeLevel.percent(.nan))
    }
}
