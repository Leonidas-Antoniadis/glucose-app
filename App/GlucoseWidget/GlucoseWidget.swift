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
            GlucoseWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Glucose")
        .description("Latest glucose value, trend and the last 3 hours.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// The widget's view (in Shared, so the app can draw it for screenshots) at this widget's size.
struct GlucoseWidgetEntryView: View {
    let entry: GlucoseEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        GlucoseWidgetView(entry: entry, family: family)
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
                            if let volume = state.volumePercent, !stale {
                                VolumeBadge(percent: volume)
                                    .padding(.trailing, 6)
                            }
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
