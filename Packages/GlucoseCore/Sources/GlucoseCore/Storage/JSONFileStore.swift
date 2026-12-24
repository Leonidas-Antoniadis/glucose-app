import Foundation

/// What reading a saved file found.
public enum StoredValue<Value> {
    /// No file yet: a first launch.
    case missing
    case loaded(Value)
    /// The file is there but can't be opened. iOS keeps an app's files closed after a restart
    /// until the phone is unlocked once. Saving now would replace the real file.
    case locked
    /// The file can't be understood. It was moved aside to `keptAs` (nil if that failed, or if the
    /// file itself was gone) so a later save can't destroy it. `previous` is the copy from before
    /// the last save, if there is one and it reads.
    case damaged(keptAs: URL?, previous: Value?)
}

/// A small Codable value saved as one JSON file (settings, sensor, logbook).
///
/// With `keepsPrevious`, each save first copies the file it replaces to `<name>.previous.json`,
/// so a damaged file falls back to the copy from before the last change.
public struct JSONFileStore<Value: Codable> {
    public let url: URL
    public let keepsPrevious: Bool

    public init(url: URL, keepsPrevious: Bool = false) {
        self.url = url
        self.keepsPrevious = keepsPrevious
    }

    /// `settings.json` → `settings.previous.json`.
    public var previousURL: URL {
        url.deletingPathExtension().appendingPathExtension("previous.json")
    }

    /// The file is there but can't be opened: iOS hasn't opened the app's files since a restart.
    /// Unlike `read()`, this changes nothing on disk.
    public var isLocked: Bool {
        FileManager.default.fileExists(atPath: url.path) && (try? Data(contentsOf: url)) == nil
    }

    /// Reads the file. A file that can't be understood is moved aside first, so nothing saved
    /// later replaces it.
    public func read() -> StoredValue<Value> {
        guard FileManager.default.fileExists(atPath: url.path) else {
            // Gone, though "Delete all data" removes the copy too: the copy is the best there is.
            if keepsPrevious, let previous = decode(previousURL) {
                return .damaged(keptAs: nil, previous: previous)
            }
            return .missing
        }
        guard let data = try? Data(contentsOf: url) else { return .locked }
        if let value = try? JSONDecoder().decode(Value.self, from: data) {
            return .loaded(value)
        }
        return .damaged(keptAs: keepAside(), previous: keepsPrevious ? decode(previousURL) : nil)
    }

    /// The saved value, or the previous copy in place of a damaged file. Nil when there is
    /// neither, or the file can't be opened yet.
    public func load() -> Value? {
        switch read() {
        case .loaded(let value): return value
        case .damaged(_, let previous): return previous
        case .missing, .locked: return nil
        }
    }

    public func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(value)
        // Only a copy that reads is worth keeping.
        if keepsPrevious, let current = try? Data(contentsOf: url), current != data,
           (try? JSONDecoder().decode(Value.self, from: current)) != nil {
            try? current.write(to: previousURL, options: .atomic)
        }
        try data.write(to: url, options: .atomic)
    }

    /// Removes the file, its previous copy and any unreadable copies kept aside.
    public func delete() {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: url)
        try? fileManager.removeItem(at: previousURL)
        for kept in keptAside() {
            try? fileManager.removeItem(at: kept)
        }
    }

    /// The unreadable copies `read()` moved aside, oldest first.
    public func keptAside() -> [URL] {
        let folder = url.deletingLastPathComponent()
        let prefix = url.deletingPathExtension().lastPathComponent + ".unreadable-"
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasPrefix(prefix) }.sorted().map { folder.appendingPathComponent($0) }
    }

    private func decode(_ file: URL) -> Value? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    /// `settings.json` → `settings.unreadable-20261224-031500-123.json`, named by the time (UTC).
    private func keepAside() -> URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let name = url.deletingPathExtension().lastPathComponent
        let kept = url.deletingLastPathComponent()
            .appendingPathComponent("\(name).unreadable-\(formatter.string(from: Date())).json")
        do {
            try FileManager.default.moveItem(at: url, to: kept)
            return kept
        } catch {
            return nil
        }
    }
}

/// How the app starts from a saved file, and whether it may save over it.
public struct StoreStartup<Value> {
    /// What Home says when the saved file wasn't used as it was.
    public enum Notice: Equatable, Sendable {
        /// The file couldn't be opened. It is left as it is: nothing is saved over it.
        case notOpened
        /// The file couldn't be read, so the copy from before the last change was loaded.
        case restoredPrevious
        /// The file couldn't be read and there was no earlier copy: standard settings.
        case startedOver
    }

    public let value: Value
    /// False while the file can't be opened: a save would replace it with `value`.
    public let canSave: Bool
    public let notice: Notice?

    public init(_ stored: StoredValue<Value>, defaults: @autoclosure () -> Value) {
        switch stored {
        case .missing:
            (value, canSave, notice) = (defaults(), true, nil)
        case .loaded(let saved):
            (value, canSave, notice) = (saved, true, nil)
        case .locked:
            (value, canSave, notice) = (defaults(), false, .notOpened)
        case .damaged(_, let previous?):
            (value, canSave, notice) = (previous, true, .restoredPrevious)
        case .damaged(_, nil):
            (value, canSave, notice) = (defaults(), true, .startedOver)
        }
    }
}
