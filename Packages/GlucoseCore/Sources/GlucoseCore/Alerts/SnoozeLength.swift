import Foundation

/// The snooze lengths the alert editors step through, and how they are written.
public enum SnoozeLength {
    /// 5-minute steps up to an hour, 15-minute steps up to 2 hours, then half hours.
    public static func choices(upTo longest: Int) -> [Int] {
        let steps = Array(stride(from: 5, through: 60, by: 5))
            + Array(stride(from: 75, through: 120, by: 15))
            + Array(stride(from: 150, through: max(longest, 150), by: 30))
        return steps.filter { $0 <= longest }
    }

    /// "45 min", "1 h", "1 h 30 min", "8 h".
    public static func text(minutes: Int) -> String {
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return "\(minutes) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}
