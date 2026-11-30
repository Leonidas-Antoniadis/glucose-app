import XCTest
@testable import GlucoseCore

/// Long snoozes, and snoozes that keep running when the value recovers.
final class SnoozeHoldTests: XCTestCase {
    private func engine(_ rules: [AlertRule]) throws -> AlertEngine {
        AlertEngine(ruleSet: try AlertRuleSet(rules: rules, trendAlerts: []), calendar: TestSupport.utc)
    }

    private func time(_ minute: Int) -> Date {
        TestSupport.noon.addingTimeInterval(Double(minute) * 60)
    }

    /// Feeds (minute, value) readings and returns the kinds of alert sent at each minute that sent one.
    private func feed(_ engine: inout AlertEngine, _ readings: [(Int, Double)]) -> [Int: [AlertEvent.Kind]] {
        var sent: [Int: [AlertEvent.Kind]] = [:]
        for (minute, value) in readings {
            let kinds = engine.process(TestSupport.reading(value, minute: minute)).map(\.kind)
            if !kinds.isEmpty { sent[minute] = kinds }
        }
        return sent
    }

    /// Every 5 minutes from `from` to before `to`, going back and forth across 160: 150 (re-armed), 165.
    private func bobbing(from: Int, to: Int) -> [(Int, Double)] {
        stride(from: from, to: to, by: 5).map { ($0, ($0 / 5) % 2 == 1 ? 150 : 165) }
    }

    private func nightHigh(keeps: Bool) -> AlertRule {
        AlertRule(name: "High", direction: .high, thresholdMgdL: 160, sound: .silent, repeatIntervalMinutes: nil,
                  snoozeMinutes: 6 * 60, keepsSnoozeAfterRecovery: keeps)
    }

    func testSnoozeKeptAfterRecoveryStaysQuietForItsWholeLength() throws {
        let high = nightHigh(keeps: true)
        var e = try engine([high])
        XCTAssertEqual(feed(&e, [(0, 170)]), [0: [.initial]])
        XCTAssertTrue(e.acknowledge(ruleID: high.id, at: time(0)))

        XCTAssertEqual(feed(&e, bobbing(from: 5, to: 360)), [:], "six hours of crossing back and forth stay quiet")
        XCTAssertEqual(e.snoozedUntil(high.id, now: time(355)), time(360))
        XCTAssertTrue(e.log.contains { $0.contains("re-armed High at 150 mg/dL, still snoozed until") }, "\(e.log)")
        XCTAssertTrue(e.log.contains { $0.contains("High stays quiet: snoozed") })

        XCTAssertEqual(feed(&e, [(360, 165)]), [360: [.initial]], "alerts again once the snooze is over")
    }

    func testSnoozeEndsOnRecoveryByDefault() throws {
        let high = nightHigh(keeps: false)
        var e = try engine([high])
        _ = feed(&e, [(0, 170)])
        XCTAssertTrue(e.acknowledge(ruleID: high.id, at: time(0)))
        XCTAssertEqual(feed(&e, [(5, 150), (10, 165)]), [10: [.initial]])
    }

    func testUrgentLowNeverKeepsItsSnoozeAndSnoozesAtMostFourHours() throws {
        let urgent = AlertRule(name: "Urgent low", direction: .low, thresholdMgdL: 55, sound: .silent,
                               repeatIntervalMinutes: nil, snoozeMinutes: 8 * 60, keepsSnoozeAfterRecovery: true)
        XCTAssertTrue(urgent.isUrgentLow)
        XCTAssertFalse(urgent.snoozeHoldsAfterRecovery)
        XCTAssertEqual(urgent.effectiveSnoozeMinutes, 4 * 60)

        var e = try engine([urgent])
        _ = feed(&e, [(0, 50)])
        XCTAssertTrue(e.acknowledge(ruleID: urgent.id, at: time(0)))
        XCTAssertEqual(feed(&e, [(5, 70), (10, 50)]), [10: [.initial]], "a new low after a recovery alerts")

        XCTAssertTrue(e.acknowledge(ruleID: urgent.id, at: time(10)))
        let staying = stride(from: 15, through: 250, by: 5).map { ($0, 50.0) }
        XCTAssertEqual(feed(&e, staying), [250: [.afterSnooze]], "4 hours, not 8")
    }

    func testLongSnoozeIsKeptForALowAboveTheUrgentLine() throws {
        let low = AlertRule(name: "Low", direction: .low, thresholdMgdL: 75, sound: .silent,
                            snoozeMinutes: 8 * 60, keepsSnoozeAfterRecovery: true)
        XCTAssertFalse(low.isUrgentLow)
        XCTAssertTrue(low.snoozeHoldsAfterRecovery)
        XCTAssertEqual(low.effectiveSnoozeMinutes, 8 * 60)
    }

    func testAMoreSevereLowEndsTheKeptSnooze() throws {
        let low = AlertRule(name: "Low", direction: .low, thresholdMgdL: 75, sound: .silent, repeatIntervalMinutes: 10,
                            snoozeMinutes: 8 * 60, keepsSnoozeAfterRecovery: true)
        let urgent = AlertRule(name: "Urgent low", direction: .low, thresholdMgdL: 55, sound: .silent, repeatIntervalMinutes: 5)
        var e = try engine([low, urgent])
        _ = feed(&e, [(0, 72)])
        XCTAssertTrue(e.acknowledge(ruleID: low.id, at: time(0)))
        XCTAssertEqual(feed(&e, [(1, 90), (2, 70)]), [:], "recovered and low again: still snoozed")

        XCTAssertEqual(e.process(TestSupport.reading(54, minute: 3)).map(\.ruleName), ["Urgent low"])
        XCTAssertTrue(e.log.contains { $0.contains("suppressed Low (covered by Urgent low) at 54 mg/dL, ending its snooze") }, "\(e.log)")
        // Back above 55 with nobody answering: the lighter low reminds instead of staying snoozed all night.
        let after = feed(&e, (4...13).map { ($0, 58.0) })
        XCTAssertEqual(after, [13: [.reminder(count: 1)]])

        // Snoozing now snoozes both again, the lighter one for its full length.
        XCTAssertTrue(e.acknowledge(ruleID: low.id, at: time(13)))
        XCTAssertEqual(e.snoozedUntil(low.id, now: time(13)), time(13 + 8 * 60))
    }

    func testAMoreSevereHighEndsTheSnoozeOfAHighStillSounding() throws {
        let high = AlertRule(name: "High", direction: .high, thresholdMgdL: 160, sound: .silent, repeatIntervalMinutes: 30,
                             snoozeMinutes: 8 * 60, keepsSnoozeAfterRecovery: true)
        let veryHigh = AlertRule(name: "Very high", direction: .high, thresholdMgdL: 220, sound: .silent, repeatIntervalMinutes: 30)
        var e = try engine([high, veryHigh])
        _ = feed(&e, [(0, 170)])
        XCTAssertTrue(e.acknowledge(ruleID: high.id, at: time(0)))
        XCTAssertEqual(e.process(TestSupport.reading(230, minute: 5)).map(\.ruleName), ["Very high"])
        XCTAssertTrue(e.log.contains { $0.contains("ended the snooze of High: Very high is sounding") })
        XCTAssertNil(e.snoozedUntil(high.id, now: time(5)))

        let after = feed(&e, stride(from: 10, through: 30, by: 5).map { ($0, 200.0) })
        XCTAssertEqual(after, [30: [.reminder(count: 1)]], "High reminds on its own interval")
    }

    func testEndingAKeptSnoozeLetsTheNextCrossingAlert() throws {
        let high = nightHigh(keeps: true)
        var e = try engine([high])
        _ = feed(&e, [(0, 170)])
        XCTAssertTrue(e.acknowledge(ruleID: high.id, at: time(0)))
        XCTAssertEqual(feed(&e, [(5, 150), (10, 165)]), [:])
        XCTAssertNotNil(e.snoozedUntil(high.id, now: time(10)))

        e.endSnooze(ruleID: high.id, at: time(10))
        XCTAssertNil(e.snoozedUntil(high.id, now: time(10)))
        XCTAssertEqual(feed(&e, [(11, 166)]), [11: [.initial]])
        XCTAssertTrue(e.log.contains { $0.contains("snooze of High ended early") })
    }

    func testEndingTheSnoozeOfASoundingAlertSaysSnoozeOver() throws {
        let high = nightHigh(keeps: true)
        var e = try engine([high])
        _ = feed(&e, [(0, 170)])
        XCTAssertTrue(e.acknowledge(ruleID: high.id, at: time(0)))
        XCTAssertEqual(feed(&e, [(1, 172)]), [:])
        e.endSnooze(ruleID: high.id, at: time(1))
        XCTAssertEqual(feed(&e, [(2, 172)]), [2: [.afterSnooze]])
    }

    func testKeptSnoozeSurvivesARelaunch() throws {
        let high = nightHigh(keeps: true)
        var e = try engine([high])
        _ = feed(&e, [(0, 170)])
        XCTAssertTrue(e.acknowledge(ruleID: high.id, at: time(0)))
        _ = feed(&e, [(1, 150)])
        let saved = try JSONEncoder().encode(e.snapshot)

        var relaunched = try engine([high])
        relaunched.restore(try JSONDecoder().decode(AlertEngine.Snapshot.self, from: saved), now: time(2))
        XCTAssertEqual(feed(&relaunched, [(2, 165), (7, 168)]), [:], "still snoozed after the relaunch")
    }

    func testRulesSavedBeforeTheOptionStillLoad() throws {
        let rule = AlertRule(name: "High", direction: .high, thresholdMgdL: 160, sound: .tune(name: "alarm_high"),
                             repeatIntervalMinutes: nil, snoozeMinutes: 90, keepsSnoozeAfterRecovery: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(rule)
        XCTAssertEqual(try JSONDecoder().decode(AlertRule.self, from: data), rule)

        let json = String(decoding: data, as: UTF8.self)
        let oldJSON = json.replacingOccurrences(of: "\"keepsSnoozeAfterRecovery\":true,", with: "")
        XCTAssertNotEqual(oldJSON, json)
        let old = try JSONDecoder().decode(AlertRule.self, from: Data(oldJSON.utf8))
        var expected = rule
        expected.keepsSnoozeAfterRecovery = false
        XCTAssertEqual(old, expected)
    }

    func testSnoozeLengthChoices() {
        let night = SnoozeLength.choices(upTo: AlertRule.longestSnoozeMinutes)
        XCTAssertEqual(night.prefix(3), [5, 10, 15])
        XCTAssertEqual(night.filter { (55...150).contains($0) }, [55, 60, 75, 90, 105, 120, 150])
        XCTAssertEqual(night.last, 12 * 60)
        XCTAssertEqual(SnoozeLength.choices(upTo: AlertRule.longestUrgentLowSnoozeMinutes).last, 240)
        XCTAssertEqual(SnoozeLength.choices(upTo: 30).last, 30)
    }

    func testSnoozeLengthText() {
        XCTAssertEqual(SnoozeLength.text(minutes: 45), "45 min")
        XCTAssertEqual(SnoozeLength.text(minutes: 60), "1 h")
        XCTAssertEqual(SnoozeLength.text(minutes: 90), "1 h 30 min")
        XCTAssertEqual(SnoozeLength.text(minutes: 480), "8 h")
    }
}
