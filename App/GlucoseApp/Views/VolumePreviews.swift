import SwiftUI
import WidgetKit

// The volume next to the time, for CI screenshots: a scripted simulator can't show the real Lock
// Screen or Home Screen, so the app draws the real card and widget views with set volumes.

private enum VolumePreviewData {
    /// Three hours ending a minute ago, one point per 5 minutes, around `mgdL`.
    static func snapshot(mgdL: Double, arrow: String, volume: Int) -> WidgetSnapshot {
        let now = Date().addingTimeInterval(-60)
        let points = (0..<36).map { index in
            WidgetSnapshot.Point(date: now.addingTimeInterval(Double(index - 35) * 300),
                                 mgdL: mgdL + sin(Double(35 - index) / 6) * 30)
        }
        return WidgetSnapshot(mgdL: mgdL, timestamp: now, arrow: arrow, unitRaw: "mgdL", points: points, volumePercent: volume)
    }

    static func entry(mgdL: Double, arrow: String, volume: Int) -> GlucoseEntry {
        GlucoseEntry(date: Date(), snapshot: snapshot(mgdL: mgdL, arrow: arrow, volume: volume))
    }
}

/// The Lock Screen: a Lock Screen widget, then the card at 75%, during a low at 31%, and muted.
struct LockScreenVolumePreview: View {
    var body: some View {
        let lowAlert = ActivityAlert(name: "Low", ruleID: UUID().uuidString, isLow: true, since: PreviewClock.at(minutes: -6),
                                     allowsSleep: true)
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
                    GlucoseWidgetView(entry: VolumePreviewData.entry(mgdL: 112, arrow: "→", volume: 75), family: .accessoryRectangular)
                        .frame(width: 160, height: 72)
                        .padding(.bottom, 10)
                    card(mgdL: 112, arrow: "→", change: 2, points: [104, 106, 109, 111, 110, 108, 109, 111, 113, 112, 111, 112, 112], volume: 75)
                    card(mgdL: 64, arrow: "↘", change: -9, points: [118, 112, 106, 99, 93, 88, 84, 79, 75, 72, 69, 66, 64],
                         volume: 31, alert: lowAlert)
                    card(mgdL: 128, arrow: "↗", change: 6, points: [110, 111, 113, 114, 116, 117, 119, 120, 122, 124, 125, 127, 128], volume: 0)
                }
                .padding(.horizontal, 12)
            }
        }
        .environment(\.colorScheme, .dark)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func card(mgdL: Double, arrow: String, change: Double, points: [Double], volume: Int,
                      alert: ActivityAlert? = nil) -> some View {
        let state = GlucoseActivityAttributes.ContentState(
            mgdL: mgdL, arrow: arrow, timestamp: Date().addingTimeInterval(-60), unitRaw: "mgdL",
            alert: alert, points: points, change15: change, volumePercent: volume)
        return LiveActivityLockScreenView(state: state, isStale: false)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// The Home Screen widgets: small at 100% and muted, medium at 44%.
struct HomeScreenVolumePreview: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.55, green: 0.75, blue: 0.95), Color(red: 0.25, green: 0.45, blue: 0.80)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 24) {
                HStack(spacing: 22) {
                    widget(.systemSmall, mgdL: 112, arrow: "→", volume: 100)
                    widget(.systemSmall, mgdL: 186, arrow: "↗", volume: 0)
                }
                widget(.systemMedium, mgdL: 98, arrow: "↘", volume: 44)
                Spacer()
            }
            .padding(.top, 40)
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func widget(_ family: WidgetFamily, mgdL: Double, arrow: String, volume: Int) -> some View {
        GlucoseWidgetView(entry: VolumePreviewData.entry(mgdL: mgdL, arrow: arrow, volume: volume), family: family)
            .padding(16)
            .frame(width: family == .systemMedium ? 338 : 158, height: 158)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
