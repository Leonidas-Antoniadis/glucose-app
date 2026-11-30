import XCTest
@testable import GlucoseCore

/// Sleep: an alert stays quiet for 6 hours, through recoveries and new crossings.
final class SleepTests: XCTestCase {
    private func engine(_ rules: [AlertRule], trend: [TrendAlert] = []) throws -> AlertEngine {
        AlertEngine(ruleSet: try AlertRuleSet(rules: rules, trendAlerts: trend), calendar: TestSupport.utc)
    }

    private func time(_ minute: Int) -> Date {
        TestSupport.noon.addingTimeInterval(Double(minute) * 60)
    }

    /// Feeds (minute, value) readings and returns the alerts sent, by minute.
    private func feed(_ engine: inout AlertEngine, _ readings: [(Int, Double)]) -> [Int: [String]] {
        var sent: [Int: [String]] = [:]
        for (minute, value) in readings {
            let names = engine.process(TestSupport.reading(value, minute: minute)).map { "\($0.ruleName) \($0.kind)" }
            if !names.isEmpty { sent[minute] = names }
        }
        return sent
    }

    /// Every 5 minutes from `from` to before `to`, back and forth across 160: 150 (re-armed), 165.
    private func bobbing(from: Int, to: Int) -> [(Int, Double)] {
        stride(from: from, to: to, by: 5).map { ($0, ($0 / 5) % 2 == 1 ? 150 : 165) }
    }

    private let high = AlertRule(name: "High", direction: .high, thresholdMgdL: 160, sound: .silent, repeatIntervalMinutes: nil,
                                 allowsSleep: true)
    private let low = AlertRule(name: "Low", direction: .low, thresholdMgdL: 75, sound: .silent, repeatIntervalMinutes: 10,
                                allowsSleep: true)
    /// Sleep isn't turned on for it.
    private let urgent = AlertRule(name: "Urgent low", direction: .low, thresholdMgdL: 55, sound: .silent, repeatIntervalMinutes: 5)

    func testSleepIsOffUntilTurnedOnForAnAlert() throws {
        XCTAssertFalse(AlertRule(name: "Any", direction: .low, thresholdMgdL: 70, sound: .silent).allowsSleep)
        XCTAssertFalse(TrendAlert.defaults().contains { $0.allowsSleep })

        var e = try engine([high, urgent])
        XCTAssertEqual(e.process(TestSupport.reading(54, minute: 0)).map(\.allowsSleep), [false])
        XCTAssertFalse(e.sleep(ruleID: urgent.id, at: time(0)), "no Sleep for an alert without the option")
        XCTAssertNil(e.asleepUntil(urgent.id, now: time(0)))
        XCTAssertTrue(e.log.contains { $0.hasSuffix("ignored sleep for Urgent low: Sleep is off for it") })
        XCTAssertEqual(feed(&e, [(5, 54)]), [5: ["Urgent low reminder(count: 1)"]])

        XCTAssertEqual(e.process(TestSupport.reading(170, minute: 6)).map(\.allowsSleep), [true], "the event says to offer Sleep")
    }

    func testSettingsSavedBeforeSleepStillLoad() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let ruleJSON = String(decoding: try encoder.encode(high), as: UTF8.self)
        let oldRule = ruleJSON.replacingOccurrences(of: "\"allowsSleep\":true,", with: "")
        XCTAssertNotEqual(oldRule, ruleJSON)
        var expectedRule = high
        expectedRule.allowsSleep = false
        XCTAssertEqual(try JSONDecoder().decode(AlertRule.self, from: Data(oldRule.utf8)), expectedRule)
        XCTAssertEqual(try JSONDecoder().decode(AlertRule.self, from: Data(ruleJSON.utf8)), high)

        var trend = TrendAlert.defaults()[0]
        trend.allowsSleep = true
        let trendJSON = String(decoding: try encoder.encode(trend), as: UTF8.self)
        let oldTrend = trendJSON.replacingOccurrences(of: "\"allowsSleep\":true,", with: "")
        XCTAssertNotEqual(oldTrend, trendJSON)
        trend.allowsSleep = false
        XCTAssertEqual(try JSONDecoder().decode(TrendAlert.self, from: Data(oldTrend.utf8)), trend)
    }

    func testSleepStaysQuietForSixHoursThroughRecoveries() throws {
        var e = try engine([high])
        XCTAssertEqual(feed(&e, [(0, 170)]), [0: ["High initial"]])
        XCTAssertTrue(e.sleep(ruleID: high.id, at: time(0)))
        XCTAssertEqual(e.asleepUntil(high.id, now: time(0)), time(360))

        XCTAssertEqual(feed(&e, bobbing(from: 5, to: 360)), [:], "six hours of crossing back and forth stay quiet")
        XCTAssertTrue(e.log.contains { $0.hasSuffix("put High to sleep until 2026-01-05 18:00:00") }, "\(e.log)")
        XCTAssertTrue(e.log.contains { $0.contains("re-armed High at 150 mg/dL, still asleep until 2026-01-05 18:00:00") })
        XCTAssertTrue(e.log.contains { $0.contains("High stays quiet: asleep") })

        XCTAssertEqual(feed(&e, [(360, 165)]), [360: ["High initial"]], "alerts again once the 6 hours are over")
        XCTAssertNil(e.asleepUntil(high.id, now: time(360)))
    }

    func testSleepHasNoRemindersAndSaysSnoozeOverAfter() throws {
        var e = try engine([low])
        _ = feed(&e, [(0, 72)])
        e.sleep(ruleID: low.id, at: time(0))
        XCTAssertEqual(feed(&e, stride(from: 5, to: 360, by: 5).map { ($0, 72.0) }), [:])
        XCTAssertEqual(feed(&e, [(360, 72)]), [360: ["Low afterSnooze"]])
    }

    func testSnoozeStillEndsWhenTheRuleReArms() throws {
        var e = try engine([high])
        _ = feed(&e, [(0, 170)])
        XCTAssertTrue(e.acknowledge(ruleID: high.id, at: time(0)))
        XCTAssertEqual(feed(&e, [(5, 150), (10, 165)]), [10: ["High initial"]])
    }

    func testAMoreSevereAlertStillSoundsDuringSleep() throws {
        var e = try engine([low, urgent])
        _ = feed(&e, [(0, 72)])
        e.sleep(ruleID: low.id, at: time(0))
        XCTAssertNil(e.asleepUntil(urgent.id, now: time(0)), "only the lighter alert sleeps")
        XCTAssertEqual(feed(&e, [(1, 90), (2, 54)]), [2: ["Urgent low initial"]])
        // Back above 55: the sleeping lighter alert stays quiet instead of reminding.
        XCTAssertEqual(feed(&e, (3...30).map { ($0, 58.0) }), [:])
    }

    func testSleepingAnAlertAlsoSleepsTheLighterOnesSounding() throws {
        var sleepyUrgent = urgent
        sleepyUrgent.allowsSleep = true
        var lowWithoutSleep = low
        lowWithoutSleep.allowsSleep = false
        var e = try engine([lowWithoutSleep, sleepyUrgent])
        XCTAssertEqual(feed(&e, [(0, 54)]), [0: ["Urgent low initial"]])
        XCTAssertTrue(e.sleep(ruleID: urgent.id, at: time(0)))
        XCTAssertNotNil(e.asleepUntil(low.id, now: time(0)), "the lighter one sleeps along, with or without its own Sleep")
        XCTAssertEqual(feed(&e, [(5, 90), (10, 50), (15, 70), (20, 70)]), [:])
    }

    func testSleepAppliesEvenWhenTheAlertIsNotSounding() throws {
        var e = try engine([high])
        XCTAssertTrue(e.sleep(ruleID: high.id, at: time(0)))
        XCTAssertEqual(feed(&e, [(0, 170), (5, 175)]), [:])
    }

    func testWakeEndsSleepEarly() throws {
        var e = try engine([high])
        _ = feed(&e, [(0, 170)])
        e.sleep(ruleID: high.id, at: time(0))
        XCTAssertEqual(feed(&e, [(5, 150), (10, 165)]), [:])
        e.wake(ruleID: high.id, at: time(10))
        XCTAssertNil(e.asleepUntil(high.id, now: time(10)))
        XCTAssertEqual(feed(&e, [(11, 166)]), [11: ["High initial"]])
        XCTAssertTrue(e.log.contains { $0.hasSuffix("woke High") })
    }

    func testWakingASoundingAlertSoundsItAgain() throws {
        var e = try engine([high])
        _ = feed(&e, [(0, 170)])
        e.sleep(ruleID: high.id, at: time(0))
        XCTAssertEqual(feed(&e, [(1, 172)]), [:])
        e.wake(ruleID: high.id, at: time(1))
        XCTAssertEqual(feed(&e, [(2, 172)]), [2: ["High afterSnooze"]])
    }

    func testWakeAlsoWakesTheLighterOnesThatSleptWithIt() throws {
        var sleepyUrgent = urgent
        sleepyUrgent.allowsSleep = true
        var e = try engine([low, sleepyUrgent])
        _ = feed(&e, [(0, 54)])
        XCTAssertTrue(e.sleep(ruleID: urgent.id, at: time(0)))
        e.wake(ruleID: urgent.id, at: time(1))
        XCTAssertNil(e.asleepUntil(urgent.id, now: time(1)))
        XCTAssertNil(e.asleepUntil(low.id, now: time(1)))
    }

    func testSleepSurvivesARelaunchAndADataGap() throws {
        var e = try engine([high])
        _ = feed(&e, [(0, 170)])
        e.sleep(ruleID: high.id, at: time(0))
        _ = feed(&e, [(1, 150)])
        let saved = try JSONEncoder().encode(e.snapshot)

        var relaunched = try engine([high])
        relaunched.restore(try JSONDecoder().decode(AlertEngine.Snapshot.self, from: saved), now: time(2))
        XCTAssertEqual(feed(&relaunched, [(2, 165), (60, 168), (65, 170)]), [:], "still asleep after a relaunch and a 58-minute gap")
    }

    func testTrendAlertSleeps() throws {
        let falling = TrendAlert(name: "Falling", kind: .fallingFast(mgdLPerMinute: 2), sound: .silent, allowsSleep: true)
        var awake = try engine([], trend: [falling])
        let fall = (0...20).map { ($0, 200 - 3 * Double($0)) }
        XCTAssertFalse(feed(&awake, fall).isEmpty, "falls fast enough to alert")

        var e = try engine([], trend: [falling])
        XCTAssertTrue(e.sleep(ruleID: falling.id, at: time(0)))
        XCTAssertEqual(feed(&e, fall), [:])
        XCTAssertTrue(e.log.contains { $0.contains("Falling stays quiet: asleep") })
        XCTAssertNotNil(e.asleepUntil(falling.id, now: time(20)))
    }
}
