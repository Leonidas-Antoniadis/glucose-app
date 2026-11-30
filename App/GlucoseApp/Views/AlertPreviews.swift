import SwiftUI
import GlucoseCore

// Alerts in each state, for CI screenshots: a scripted simulator can't lock the phone or make a
// real alert sound on cue. Both use the real views: the Live Activity card and Home's alert row.

/// Clock times as on the screenshot's status bar (9:41), in the future when they must be: a
/// "snoozed until" or "asleep until" in the past would show the alert as sounding.
private enum PreviewClock {
    static let nineFortyOne = Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: Date()) ?? Date()

    static func at(minutes: Double) -> Date {
        nineFortyOne.addingTimeInterval(minutes * 60)
    }

    static func later(minutes: Double) -> Date {
        var date = at(minutes: minutes)
        while date <= Date() { date.addTimeInterval(86_400) }
        return date
    }
}

/// The Lock Screen with alerts that have Sleep turned on: a low sounding (Snooze, Sleep 6 h,
/// Treating), a high sounding (Snooze, Sleep 6 h), and a high asleep.
struct LockScreenAlertPreview: View {
    var body: some View {
        let lowAlert = ActivityAlert(name: "Low", ruleID: UUID().uuidString, isLow: true, since: PreviewClock.at(minutes: -6),
                                     allowsSleep: true)
        let highAlert = ActivityAlert(name: "High", ruleID: UUID().uuidString, isLow: false, since: PreviewClock.at(minutes: -24),
                                      allowsSleep: true)
        let asleepAlert = ActivityAlert(name: "High", ruleID: UUID().uuidString, isLow: false, since: PreviewClock.at(minutes: -24),
                                        asleepUntil: PreviewClock.later(minutes: 6 * 60), allowsSleep: true)
        ZStack {
            LinearGradient(colors: [Color(red: 0.08, green: 0.10, blue: 0.25), Color(red: 0.30, green: 0.16, blue: 0.40)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 10) {
                    Text(PreviewClock.nineFortyOne.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.title3.weight(.semibold))
                    Text("9:41")
                        .font(.system(size: 88, weight: .bold, design: .rounded))
                        .padding(.bottom, 6)
                    card(mgdL: 64, arrow: "↘", change: -9, points: [118, 112, 106, 99, 93, 88, 84, 79, 75, 72, 69, 66, 64], alert: lowAlert)
                    card(mgdL: 182, arrow: "↗", change: 14, points: [150, 152, 155, 158, 160, 163, 165, 168, 170, 173, 176, 179, 182], alert: highAlert)
                    card(mgdL: 171, arrow: "→", change: 2, points: [158, 163, 166, 168, 162, 157, 161, 165, 168, 170, 169, 170, 171], alert: asleepAlert)
                }
                .padding(.horizontal, 12)
            }
        }
        .environment(\.colorScheme, .dark)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func card(mgdL: Double, arrow: String, change: Double, points: [Double], alert: ActivityAlert) -> some View {
        let state = GlucoseActivityAttributes.ContentState(
            mgdL: mgdL, arrow: arrow, timestamp: Date().addingTimeInterval(-60), unitRaw: "mgdL",
            alert: alert, points: points, change15: change)
        return LiveActivityLockScreenView(state: state, isStale: false)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// Home's Recent alerts: one sounding, one snoozed and one asleep, all with Sleep turned on, and
/// one sounding without it (Snooze only).
struct HomeAlertPreview: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Recent alerts").font(.headline)
                AlertEventRow(event: event("Low", .low, 64, minutes: -6), status: AppModel.AlertStatus())
                AlertEventRow(event: event("High", .high, 182, minutes: -24),
                              status: AppModel.AlertStatus(snoozedUntil: PreviewClock.later(minutes: 6)))
                AlertEventRow(event: event("Higher", .high, 224, minutes: -95),
                              status: AppModel.AlertStatus(asleepUntil: PreviewClock.later(minutes: 265)))
                AlertEventRow(event: event("Urgent low", .low, 54, minutes: -300, allowsSleep: false), status: AppModel.AlertStatus())
                Text("Sleep 6 h shows only for alerts with it turned on (Alerts → the alert → Sleep 6 h button). It keeps that alert quiet for 6 hours whatever glucose does; a more severe alert still sounds. Snooze is unchanged.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
            .padding()
        }
        .navigationTitle("Glucose")
    }

    private func event(_ name: String, _ direction: AlertDirection, _ mgdL: Double, minutes: Double,
                       allowsSleep: Bool = true) -> AlertEvent {
        AlertEvent(ruleID: UUID(), ruleName: name, direction: direction, valueMgdL: mgdL, date: PreviewClock.at(minutes: minutes),
                   sound: .silent, isCritical: false, criticalVolume: 1, kind: .initial, allowsSleep: allowsSleep)
    }
}
