import XCTest
@testable import GlucoseCore

/// Ending a Sleep early: Wake, and turning the alert's Sleep 6 h switch off.
final class WakeTests: XCTestCase {
    private func ruleSet(_ rules: [AlertRule], trend: [TrendAlert] = []) throws -> AlertRuleSet {
        try AlertRuleSet(rules: rules, trendAlerts: trend)
    }

    private func time(_ minute: Int) -> Date {
        TestSupport.noon.addingTimeInterval(Double(minute) * 60)
    }

    private func kinds(_ engine: inout AlertEngine, _ value: Double, minute: Int) -> [AlertEvent.Kind] {
        engine.process(TestSupport.reading(value, minute: minute)).map(\.kind)
    }

    private let high = AlertRule(name: "High", direction: .high, thresholdMgdL: 160, sound: .silent, repeatIntervalMinutes: nil,
                                 allowsSleep: true)

    private func withSleep(_ rule: AlertRule, _ on: Bool) -> AlertRule {
        var copy = rule
        copy.allowsSleep = on
        return copy
    }

    func testTurningSleepOffWakesTheAlert() throws {
        var e = AlertEngine(ruleSet: try ruleSet([high]), calendar: TestSupport.utc)
        XCTAssertEqual(kinds(&e, 170, minute: 0), [.initial])
        XCTAssertTrue(e.sleep(ruleID: high.id, at: time(0)))
        XCTAssertEqual(kinds(&e, 172, minute: 1), [])

        XCTAssertTrue(e.update(ruleSet: try ruleSet([withSleep(high, false)]), at: time(1)))
        XCTAssertNil(e.asleepUntil(high.id, now: time(1)))
        XCTAssertTrue(e.log.contains { $0.hasSuffix("Sleep 6 h turned off for High") })
        XCTAssertEqual(kinds(&e, 172, minute: 2), [.afterSnooze], "still high, so it sounds again")
    }

    func testTurningSleepOffWakesTheLighterOnesThatSleptWithIt() throws {
        let low = AlertRule(name: "Low", direction: .low, thresholdMgdL: 75, sound: .silent)
        let urgent = AlertRule(name: "Urgent low", direction: .low, thresholdMgdL: 55, sound: .silent, allowsSleep: true)
        var e = AlertEngine(ruleSet: try ruleSet([low, urgent]), calendar: TestSupport.utc)
        _ = kinds(&e, 54, minute: 0)
        XCTAssertTrue(e.sleep(ruleID: urgent.id, at: time(0)))
        XCTAssertNotNil(e.asleepUntil(low.id, now: time(0)))

        e.update(ruleSet: try ruleSet([low, withSleep(urgent, false)]), at: time(1))
        XCTAssertNil(e.asleepUntil(urgent.id, now: time(1)))
        XCTAssertNil(e.asleepUntil(low.id, now: time(1)))
    }

    func testOtherChangesKeepTheSleep() throws {
        var e = AlertEngine(ruleSet: try ruleSet([high]), calendar: TestSupport.utc)
        _ = kinds(&e, 170, minute: 0)
        e.sleep(ruleID: high.id, at: time(0))
        var renamed = high
        renamed.name = "Night high"
        renamed.thresholdMgdL = 165
        XCTAssertFalse(e.update(ruleSet: try ruleSet([renamed]), at: time(1)))
        XCTAssertNotNil(e.asleepUntil(high.id, now: time(1)))
        XCTAssertEqual(kinds(&e, 175, minute: 2), [])
    }

    func testTurningSleepOffForAnAwakeAlertChangesNothing() throws {
        var e = AlertEngine(ruleSet: try ruleSet([high]), calendar: TestSupport.utc)
        _ = kinds(&e, 170, minute: 0)
        XCTAssertFalse(e.update(ruleSet: try ruleSet([withSleep(high, false)]), at: time(1)))
        XCTAssertFalse(e.log.contains { $0.contains("turned off") })
    }

    func testTurningSleepOffWakesATrendAlert() throws {
        var falling = TrendAlert(name: "Falling", kind: .fallingFast(mgdLPerMinute: 2), sound: .silent, allowsSleep: true)
        var e = AlertEngine(ruleSet: try ruleSet([], trend: [falling]), calendar: TestSupport.utc)
        XCTAssertTrue(e.sleep(ruleID: falling.id, at: time(0)))
        falling.allowsSleep = false
        XCTAssertTrue(e.update(ruleSet: try ruleSet([], trend: [falling]), at: time(1)))
        XCTAssertNil(e.asleepUntil(falling.id, now: time(1)))
    }

    func testWakeOnAnAlertThatIsNotAsleepDoesNothing() throws {
        var e = AlertEngine(ruleSet: try ruleSet([high]), calendar: TestSupport.utc)
        _ = kinds(&e, 170, minute: 0)
        e.wake(ruleID: high.id, at: time(1))
        XCTAssertFalse(e.log.contains { $0.contains("woke") })
        XCTAssertEqual(kinds(&e, 172, minute: 2), [], "no repeats set, and nothing woke it")
    }
}
