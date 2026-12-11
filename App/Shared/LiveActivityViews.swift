import SwiftUI
import AppIntents

// The Lock Screen card's parts. Shared so the app can draw the same card for screenshots.

enum WidgetColors {
    static func color(mgdL: Double) -> Color {
        RangePalette.color(mgdL: mgdL)
    }
}

extension ActivityAlert {
    var isSnoozed: Bool { (snoozedUntil ?? .distantPast) > Date() }
    var isAsleep: Bool { (asleepUntil ?? .distantPast) > Date() }
    var offersSleep: Bool { allowsSleep == true }
    /// Snooze and Treating until snoozed, Sleep (if turned on) until asleep, then Wake.
    var hasButtons: Bool { isAsleep || !isSnoozed || offersSleep }
}

/// "LOWER · since 3:05 AM", or with "snoozed until 3:35 AM" or "asleep until 9:05 AM".
struct AlertBannerText: View {
    let alert: ActivityAlert

    var body: some View {
        let since = alert.since.formatted(date: .omitted, time: .shortened)
        if let until = alert.asleepUntil, alert.isAsleep {
            Text("\(alert.name.uppercased()) · since \(since) · asleep until \(until.formatted(date: .omitted, time: .shortened))")
        } else if let until = alert.snoozedUntil, alert.isSnoozed {
            Text("\(alert.name.uppercased()) · since \(since) · snoozed until \(until.formatted(date: .omitted, time: .shortened))")
        } else {
            Text("\(alert.name.uppercased()) · since \(since)")
        }
    }
}

/// Snooze, Sleep 6 h (for an alert with it turned on), and Treating for a low. They run in the app
/// without opening it. Once snoozed only Sleep is left; once asleep, Wake.
struct AlertButtons: View {
    let alert: ActivityAlert

    var body: some View {
        if alert.isAsleep {
            Button(intent: WakeAlertIntent(ruleID: alert.ruleID)) {
                Label("Wake", systemImage: "sun.max.fill")
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .background(Color.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.semibold))
        } else {
            actions
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            if !alert.isSnoozed {
                Button(intent: SnoozeAlertIntent(ruleID: alert.ruleID)) {
                    Label("Snooze", systemImage: "bell.slash")
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(Color.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
            if alert.offersSleep {
                Button(intent: SleepAlertIntent(ruleID: alert.ruleID)) {
                    Label("Sleep 6 h", systemImage: "moon.zzz.fill")
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(Color.indigo.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
            if alert.isLow, !alert.isSnoozed {
                Button(intent: TreatingLowIntent(ruleID: alert.ruleID)) {
                    Label("Treating", systemImage: "drop.fill")
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(Color.orange.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(RangePalette.warningText)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// The Lock Screen card. During an alert it gets a red (low) or orange (high) banner with the
/// rule name and since when, the last hour's shape, and Snooze, Sleep (if turned on) and Treating.
struct LiveActivityLockScreenView: View {
    let state: GlucoseActivityAttributes.ContentState
    let isStale: Bool

    // iOS cuts a Lock Screen Live Activity at 160 pt. With an alert: banner ~26, value row ~49,
    // subline ~16, buttons ~40, bottom padding 10, about 141 pt.
    var body: some View {
        let stale = isStale || GlucoseShared.isStale(timestamp: state.timestamp, at: Date())
        let valueColor = stale ? Color.secondary : WidgetColors.color(mgdL: state.mgdL)
        // An old card doesn't offer Snooze: whatever was sounding then may be over by now.
        let alert = stale ? nil : state.alert
        VStack(alignment: .leading, spacing: 0) {
            if let alert {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    AlertBannerText(alert: alert)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .font(.caption.bold())
                .foregroundStyle(alert.isLow ? RangePalette.color(zone: 0) : RangePalette.warningText)
                .padding(.horizontal, 16)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((alert.isLow ? Color.red : Color.orange).opacity(0.18))
            }
            HStack(alignment: .center, spacing: 10) {
                Text(state.shownValue)
                    .font(.system(size: alert == nil ? 44 : 36, weight: .bold, design: .rounded))
                    .foregroundStyle(valueColor)
                    .strikethrough(stale)
                    .lineLimit(1)
                    .layoutPriority(1)
                Text(stale ? "old" : state.shownArrow)
                    .font(stale ? .headline : .title)
                    .foregroundStyle(valueColor)
                Spacer(minLength: 4)
                if let points = state.points, points.count >= 2, state.hidesValue != true {
                    LastHourLine(points: points, color: valueColor)
                        .frame(width: 100, height: alert == nil ? 40 : 32)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(GlucoseShared.spokenValue(state.shownValue, unitRaw: state.unitRaw, arrow: state.arrow,
                                                          stale: stale, demo: state.isDemo == true))
            .padding(.horizontal, 16)
            .padding(.top, alert == nil ? 12 : 6)
            HStack(spacing: 8) {
                subline
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                // As old as the value: an old card doesn't show it.
                if let volume = state.volumePercent, !stale {
                    VolumeBadge(percent: volume)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            if let alert, alert.hasButtons {
                AlertButtons(alert: alert)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
        }
        .padding(.bottom, alert == nil ? 12 : 10)
        .accessibilityElement(children: .contain)
    }

    /// "mg/dL · −9 in 15 min · 1 min ago"
    private var subline: Text {
        let unit = state.isDemo == true ? "Demo · \(GlucoseShared.unitSymbol(state.unitRaw))" : GlucoseShared.unitSymbol(state.unitRaw)
        var text = Text(unit)
        if let change = state.formattedChange {
            text = text + Text(" · \(change) in 15 min")
        }
        return text + Text(" · ") + Text(state.timestamp, style: .relative) + Text(" ago")
    }
}

/// The media volume, kept small and grey: a speaker whose waves fill with the level, and the
/// percent; crossed out when muted. Alarms the app plays itself use this volume, so a glance
/// tells whether an alert marked to sound through Silent mode will be heard.
struct VolumeBadge: View {
    let percent: Int

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: percent == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                  variableValue: Double(percent) / 100)
            Text("\(percent)%")
                .monospacedDigit()
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(percent == 0 ? "Volume muted" : "Volume \(percent) percent")
    }
}

/// The last hour as a line, with the target range behind it.
struct LastHourLine: View {
    let points: [Double]
    let color: Color

    var body: some View {
        Canvas { context, size in
            let low = min(60, (points.min() ?? 60) - 10)
            let high = max(200, (points.max() ?? 200) + 10)
            func y(_ value: Double) -> CGFloat { size.height * (1 - (value - low) / (high - low)) }
            context.fill(Path(CGRect(x: 0, y: y(180), width: size.width, height: y(70) - y(180))),
                         with: .color(Color.green.opacity(0.14)))
            var line = Path()
            for (index, value) in points.enumerated() {
                let point = CGPoint(x: size.width * CGFloat(index) / CGFloat(max(points.count - 1, 1)), y: y(value))
                if index == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if let last = points.last {
                let center = CGPoint(x: size.width, y: y(last))
                context.fill(Path(ellipseIn: CGRect(x: center.x - 3.5, y: center.y - 3.5, width: 7, height: 7)), with: .color(color))
            }
        }
        .accessibilityLabel("Last hour")
    }
}
