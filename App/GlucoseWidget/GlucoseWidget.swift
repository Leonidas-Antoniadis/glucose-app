import WidgetKit
import SwiftUI
import Charts
import AppIntents

@main
struct GlucoseWidgetBundle: WidgetBundle {
    var body: some Widget {
        GlucoseWidget()
        GlucoseLiveActivity()
    }
}

struct GlucoseEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?

    /// Older than 10 minutes at the time this entry is shown, or dated in the future.
    var isStale: Bool {
        guard let snapshot else { return true }
        return GlucoseShared.isStale(timestamp: snapshot.timestamp, at: date)
    }
}

struct GlucoseProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlucoseEntry {
        GlucoseEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (GlucoseEntry) -> Void) {
        // Only the gallery preview gets the made-up value: with no saved data the widget says
        // "Open the app" instead of showing a value that looks current.
        completion(GlucoseEntry(date: Date(), snapshot: context.isPreview ? .placeholder : WidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlucoseEntry>) -> Void) {
        // The app reloads timelines on new data; entries every 5 minutes keep the age and stale state honest.
        let snapshot = WidgetSnapshot.load()
        let now = Date()
        let entries = (0..<7).map { GlucoseEntry(date: now.addingTimeInterval(Double($0) * 300), snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

struct GlucoseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GlucoseWidget", provider: GlucoseProvider()) { entry in
            GlucoseWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Glucose")
        .description("Latest glucose value, trend and the last 3 hours.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct GlucoseWidgetView: View {
    let entry: GlucoseEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = entry.snapshot {
            let stale = entry.isStale
            let demo = snapshot.isDemo == true
            Group {
                content(snapshot, stale: stale, demo: demo)
            }
            // VoiceOver hears "115 mg/dL, rising" or "old value" instead of arrow glyph names.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(GlucoseShared.spokenValue(
                [.accessoryInline, .accessoryCircular, .accessoryRectangular].contains(family) ? snapshot.lockScreenValue : snapshot.formattedValue,
                unitRaw: snapshot.unitRaw, arrow: snapshot.arrow, stale: stale, demo: demo))
        } else {
            VStack(alignment: .leading) {
                Text("--").font(.largeTitle.bold())
                Text("Open the app").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func content(_ snapshot: WidgetSnapshot, stale: Bool, demo: Bool) -> some View {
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
                        Text(demo ? "Demo" : (stale ? "Old value" : "Now"))
                            .font(.caption2)
                        (Text(snapshot.timestamp, style: .relative) + Text(" ago")).font(.caption)
                    }
                    Spacer()
                }
            case .systemMedium:
                HStack(spacing: 12) {
                    valueStack(snapshot, stale: stale, demo: demo)
                    Sparkline(points: snapshot.points)
                }
            default:
                valueStack(snapshot, stale: stale, demo: demo)
            }
    }

    private func valueStack(_ snapshot: WidgetSnapshot, stale: Bool, demo: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(snapshot.formattedValue)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(stale ? Color.secondary : WidgetColors.color(mgdL: snapshot.mgdL))
                    .strikethrough(stale)
                    .minimumScaleFactor(0.6)
                Text(stale ? "" : snapshot.arrow).font(.title2)
            }
            Text(demo ? "\(snapshot.unitSymbol) · DEMO" : snapshot.unitSymbol).font(.caption).foregroundStyle(.secondary)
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

struct GlucoseLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GlucoseActivityAttributes.self) { context in
            LiveActivityLockScreenView(state: context.state, isStale: context.isStale)
                .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let state = context.state
            let stale = context.isStale || GlucoseShared.isStale(timestamp: state.timestamp, at: Date())
            let color = stale ? Color.secondary : WidgetColors.color(mgdL: state.mgdL)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(state.shownValue)
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundStyle(color)
                        .strikethrough(stale)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(stale ? "old" : state.shownArrow).font(stale ? .headline : .largeTitle)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        if let alert = state.alert, !stale {
                            AlertBannerText(alert: alert)
                                .font(.caption.bold())
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .foregroundStyle(alert.isLow ? RangePalette.color(zone: 0) : RangePalette.warningText)
                        }
                        HStack {
                            Text(state.isDemo == true ? "Demo · \(GlucoseShared.unitSymbol(state.unitRaw))" : GlucoseShared.unitSymbol(state.unitRaw))
                            Spacer()
                            Text(state.timestamp, style: .relative) + Text(" ago")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        if let alert = state.alert, alert.hasButtons, !stale {
                            AlertButtons(alert: alert)
                        }
                    }
                }
            } compactLeading: {
                Text(state.shownValue)
                    .bold()
                    .foregroundStyle(stale ? color : state.alert.map { $0.isLow ? Color.red : Color.orange } ?? color)
                    .strikethrough(stale)
            } compactTrailing: {
                Text(stale ? "old" : state.shownArrow)
            } minimal: {
                Text(state.shownValue)
                    .font(.caption2.bold())
                    .foregroundStyle(color)
                    .strikethrough(stale)
            }
        }
    }
}
