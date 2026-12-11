import SwiftUI
import WidgetKit
import Charts

// The widgets' parts. Shared so the app can draw the same widgets for screenshots.

struct GlucoseEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?

    /// Older than 10 minutes at the time this entry is shown, or dated in the future.
    var isStale: Bool {
        guard let snapshot else { return true }
        return GlucoseShared.isStale(timestamp: snapshot.timestamp, at: date)
    }
}

struct GlucoseWidgetView: View {
    let entry: GlucoseEntry
    /// The widget passes its size from the environment; a screenshot picks one.
    let family: WidgetFamily

    var body: some View {
        if let snapshot = entry.snapshot {
            let stale = entry.isStale
            let demo = snapshot.isDemo == true
            // The volume is as old as the value: an old value doesn't show it.
            let volume = stale ? nil : snapshot.volumePercent
            Group {
                content(snapshot, stale: stale, demo: demo, volume: volume)
            }
            // VoiceOver hears "115 mg/dL, rising" or "old value" instead of arrow glyph names.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(GlucoseShared.spokenValue(
                [.accessoryInline, .accessoryCircular, .accessoryRectangular].contains(family) ? snapshot.lockScreenValue : snapshot.formattedValue,
                unitRaw: snapshot.unitRaw, arrow: snapshot.arrow, stale: stale, demo: demo)
                + (volume.map { $0 == 0 ? ", volume muted" : ", volume \($0) percent" } ?? ""))
        } else {
            VStack(alignment: .leading) {
                Text("--").font(.largeTitle.bold())
                Text("Open the app").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func content(_ snapshot: WidgetSnapshot, stale: Bool, demo: Bool, volume: Int?) -> some View {
            switch family {
            case .accessoryInline:
                // The line above the clock has no room for colour: an old value says "old" instead of an arrow.
                Text("\(demo ? "Demo " : "")\(snapshot.lockScreenValue) \(stale ? "old" : snapshot.lockScreenArrow) \(snapshot.unitSymbol)")
            case .accessoryCircular:
                VStack(spacing: 0) {
                    Text(snapshot.lockScreenValue).font(.title3.bold()).minimumScaleFactor(0.6)
                        .strikethrough(stale)
                    Text(stale ? "old" : (demo ? "demo" : snapshot.lockScreenArrow)).font(.caption)
                }
            case .accessoryRectangular:
                HStack {
                    VStack(alignment: .leading) {
                        Text("\(snapshot.lockScreenValue) \(stale ? "" : snapshot.lockScreenArrow)")
                            .font(.title2.bold())
                            .strikethrough(stale)
                        HStack(spacing: 6) {
                            Text(demo ? "Demo" : (stale ? "Old value" : "Now"))
                            if let volume {
                                VolumeBadge(percent: volume)
                            }
                        }
                        .font(.caption2)
                        (Text(snapshot.timestamp, style: .relative) + Text(" ago")).font(.caption)
                    }
                    Spacer()
                }
            case .systemMedium:
                HStack(spacing: 12) {
                    valueStack(snapshot, stale: stale, demo: demo, volume: volume)
                    Sparkline(points: snapshot.points)
                }
            default:
                valueStack(snapshot, stale: stale, demo: demo, volume: volume)
            }
    }

    private func valueStack(_ snapshot: WidgetSnapshot, stale: Bool, demo: Bool, volume: Int?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(snapshot.formattedValue)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(stale ? Color.secondary : WidgetColors.color(mgdL: snapshot.mgdL))
                    .strikethrough(stale)
                    .minimumScaleFactor(0.6)
                Text(stale ? "" : snapshot.arrow).font(.title2)
            }
            // The volume shares the unit's line: the time below needs the whole width.
            HStack(spacing: 4) {
                Text(demo ? "\(snapshot.unitSymbol) · DEMO" : snapshot.unitSymbol)
                Spacer(minLength: 0)
                if let volume {
                    VolumeBadge(percent: volume)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            (Text(snapshot.timestamp, style: .relative) + Text(" ago")).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Sparkline: View {
    let points: [WidgetSnapshot.Point]

    var body: some View {
        let start = points.first?.date ?? Date()
        let end = points.last?.date ?? Date()
        // Deep lows (down to LO, 39 mg/dL) stay inside the chart.
        let bottom = min(40, (points.map(\.mgdL).min() ?? 40) - 5)
        Chart {
            RectangleMark(xStart: .value("Start", start), xEnd: .value("End", end),
                          yStart: .value("Low", 70), yEnd: .value("High", 180))
                .foregroundStyle(.green.opacity(0.15))
            ForEach(points, id: \.date) { point in
                LineMark(x: .value("Time", point.date), y: .value("Glucose", point.mgdL))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(.primary)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: bottom...max(250, points.map(\.mgdL).max() ?? 0))
        .chartPlotStyle { $0.clipped() }
    }
}
