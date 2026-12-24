import Foundation
import Security
import GlucoseCore

/// What the automatic backup remembers: the folder, and how the last run went. In its own file,
/// not in the settings, so a backup restored on another phone doesn't bring a folder that phone
/// can't open. The password is in the Keychain.
struct AutoBackupState: Codable, Equatable {
    /// A bookmark to the folder chosen in Files. Nil while automatic backup is off.
    var folderBookmark: Data? = nil
    var folderName: String? = nil
    var lastBackupAt: Date? = nil
    /// The app version and build that made the last backup: a different one means an update.
    var lastBackupBuild: String? = nil
    var lastFileName: String? = nil
    var lastFailureAt: Date? = nil
    var lastError: String? = nil
    /// "Not now" on Home's offer to set it up.
    var offerDismissedAt: Date? = nil

    var isOn: Bool { folderBookmark != nil }
}

enum AutoBackupError: LocalizedError {
    case keychain(OSStatus)
    case noPassword
    case folderUnavailable

    var errorDescription: String? {
        switch self {
        case .keychain: return "The password couldn't be saved on this iPhone."
        case .noPassword: return "The backup password is missing on this iPhone. Set it again in Settings → Backup and restore."
        case .folderUnavailable: return "Glucose can't open the backup folder anymore. Choose it again in Settings → Backup and restore."
        }
    }
}

/// The automatic backup's password. Kept on this iPhone only (not synced, not in device backups),
/// readable once the phone was unlocked after a restart.
enum AutoBackupKeychain {
    private static let base: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.leonidasantoniadis.glucoseapp.autobackup",
        kSecAttrAccount as String: "backup-password",
    ]

    static func save(_ password: String) throws {
        SecItemDelete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = Data(password.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw AutoBackupError.keychain(status) }
    }

    static func load() -> String? {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete() {
        SecItemDelete(base as CFDictionary)
    }
}

/// The folder chosen in Files (a folder in iCloud Drive, or On My iPhone) for automatic backups.
/// iOS gives the app lasting access to it through a bookmark.
enum BackupFolder {
    /// A bookmark for a folder just picked in Files, and the name to show for it.
    static func bookmark(for folder: URL) throws -> (bookmark: Data, name: String) {
        let accessing = folder.startAccessingSecurityScopedResource()
        defer { if accessing { folder.stopAccessingSecurityScopedResource() } }
        let bookmark = try folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        return (bookmark, displayName(of: folder))
    }

    /// "iCloud Drive" for the top of iCloud Drive (its path ends in "com~apple~CloudDocs"),
    /// otherwise the folder's name.
    static func displayName(of folder: URL) -> String {
        let accessing = folder.startAccessingSecurityScopedResource()
        defer { if accessing { folder.stopAccessingSecurityScopedResource() } }
        if let name = try? folder.resourceValues(forKeys: [.localizedNameKey]).localizedName, !name.isEmpty {
            return name
        }
        return folder.lastPathComponent
    }

    /// Saves `data` as `name` in the folder, then deletes the oldest automatic backups beyond the
    /// newest 8. Returns a new bookmark when iOS says the old one is out of date.
    static func save(_ data: Data, named name: String, inFolder bookmark: Data) throws -> Data? {
        var stale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil,
                                    bookmarkDataIsStale: &stale) else {
            throw AutoBackupError.folderUnavailable
        }
        let accessing = folder.startAccessingSecurityScopedResource()
        defer { if accessing { folder.stopAccessingSecurityScopedResource() } }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw AutoBackupError.folderUnavailable
        }
        var refreshed: Data?
        if stale {
            refreshed = try? folder.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        }

        // Coordinated, so iCloud Drive sees a whole file, never a half-written one.
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: folder.appendingPathComponent(name), options: .forReplacing,
                                       error: &coordinationError) { url in
            do { try data.write(to: url, options: .atomic) } catch { writeError = error }
        }
        if let error = writeError ?? coordinationError { throw error }

        // The old ones go only once the new one is saved.
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for old in AutoBackupPlan.filesToDelete(in: names) {
            NSFileCoordinator().coordinate(writingItemAt: folder.appendingPathComponent(old), options: .forDeleting,
                                           error: nil) { url in
                try? FileManager.default.removeItem(at: url)
            }
        }
        return refreshed
    }
}
