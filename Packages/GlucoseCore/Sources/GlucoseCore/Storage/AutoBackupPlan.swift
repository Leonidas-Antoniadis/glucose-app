import Foundation

/// When the automatic backup runs, what its files are called, and which of them are kept.
public enum AutoBackupPlan {
    /// A backup at least once a week.
    public static let interval: TimeInterval = 7 * 86_400
    /// After a failed try, the next one waits this long, so a folder that can't be opened isn't
    /// tried again with every reading.
    public static let retryAfterFailure: TimeInterval = 3600
    /// Automatic backups kept in the folder: two months of weekly ones, and the older ones go.
    public static let kept = 8
    public static let filePrefix = "Glucose auto backup "
    public static let fileExtension = "glucosebackup"

    public enum Reason: Equatable, Sendable {
        /// Never backed up since it was turned on.
        case first
        /// The app was updated since the last backup.
        case appUpdated
        /// A week has passed.
        case weekly
    }

    /// Why a backup is due now, or nil if it isn't.
    public static func due(lastBackup: Date?, lastBuild: String?, currentBuild: String,
                           lastFailure: Date?, now: Date) -> Reason? {
        if let lastFailure, now >= lastFailure, now.timeIntervalSince(lastFailure) < retryAfterFailure {
            return nil
        }
        guard let lastBackup else { return .first }
        if lastBuild != currentBuild { return .appUpdated }
        if now.timeIntervalSince(lastBackup) >= interval { return .weekly }
        // The clock was set back by more than a day: the last backup's date can't be trusted.
        if lastBackup.timeIntervalSince(now) > 86_400 { return .weekly }
        return nil
    }

    /// "Glucose auto backup 2026-12-24 21-41.glucosebackup", in local time. Names sort by date.
    public static func fileName(at date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH-mm"
        return filePrefix + formatter.string(from: date) + "." + fileExtension
    }

    /// The files in the folder to delete so only the newest `keep` automatic backups stay. Only
    /// automatic backups are ever chosen, never a backup made by hand or any other file. iCloud
    /// Drive lists a file that isn't downloaded as ".<name>.icloud": it counts as that file.
    public static func filesToDelete(in names: [String], keep: Int = kept) -> [String] {
        let backups = names.compactMap { name -> (listed: String, real: String)? in
            var real = name
            if real.hasPrefix("."), real.hasSuffix(".icloud") {
                real = String(real.dropFirst().dropLast(".icloud".count))
            }
            guard real.hasPrefix(filePrefix), real.hasSuffix("." + fileExtension) else { return nil }
            return (name, real)
        }
        .sorted { $0.real < $1.real }
        return backups.dropLast(max(keep, 1)).map(\.listed)
    }
}
