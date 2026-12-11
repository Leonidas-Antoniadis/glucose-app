import Foundation

/// The media volume as the widgets and the Lock Screen card show it. Alarms the app plays itself
/// (alerts that sound through Silent mode) use this volume.
public enum VolumeLevel {
    /// The volume as a whole percent, 0...100. Only a muted phone shows 0: any volume above it
    /// still makes a sound, so it shows at least 1. Nil for a reading that isn't a number.
    public static func percent(_ volume: Double) -> Int? {
        guard volume.isFinite else { return nil }
        let clamped = min(max(volume, 0), 1)
        guard clamped > 0 else { return 0 }
        return max(1, Int((clamped * 100).rounded()))
    }
}
