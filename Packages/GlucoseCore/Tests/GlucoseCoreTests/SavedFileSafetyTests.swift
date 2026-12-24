import XCTest
@testable import GlucoseCore

/// Saved settings must never be replaced by standard ones because a file couldn't be read: not
/// after a restart (files closed until the first unlock), and not when a file is damaged.
final class SavedFileSafetyTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("SavedFileSafety-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private let standard = AlertRuleSet.basic()

    /// The same ids each time, so two calls are equal.
    private let lowID = UUID(), highID = UUID()

    private func mine(low: Double = 75) throws -> AlertRuleSet {
        try AlertRuleSet(rules: [
            AlertRule(id: lowID, name: "Low", direction: .low, thresholdMgdL: low, sound: .silent, allowsSleep: true),
            AlertRule(id: highID, name: "High", direction: .high, thresholdMgdL: 160, sound: .silent, allowsSleep: true),
        ], trendAlerts: [])
    }

    private func store(keepsPrevious: Bool = true) -> JSONFileStore<AlertRuleSet> {
        JSONFileStore(url: directory.appendingPathComponent("settings.json"), keepsPrevious: keepsPrevious)
    }

    func testFirstLaunchStartsWithStandardSettings() {
        let startup = StoreStartup(store().read(), defaults: standard)
        XCTAssertEqual(startup.value, standard)
        XCTAssertTrue(startup.canSave)
        XCTAssertNil(startup.notice)
    }

    func testSavedSettingsLoadAsSaved() throws {
        try store().save(try mine())
        let startup = StoreStartup(store().read(), defaults: standard)
        XCTAssertEqual(startup.value, try mine())
        XCTAssertNil(startup.notice)
    }

    /// After a restart, before the first unlock: the file is there but can't be opened.
    /// (Here a folder in its place, which can't be read as a file either.)
    func testAFileThatCantBeOpenedIsNeverSavedOver() throws {
        let store = store()
        try FileManager.default.createDirectory(at: store.url, withIntermediateDirectories: true)
        XCTAssertTrue(store.isLocked)
        guard case .locked = store.read() else { return XCTFail("expected locked") }
        XCTAssertNil(store.load())

        let startup = StoreStartup(store.read(), defaults: standard)
        XCTAssertFalse(startup.canSave)
        XCTAssertEqual(startup.notice, .notOpened)
        // Reading changed nothing: it is still there, as it was.
        var isFolder: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.url.path, isDirectory: &isFolder))
        XCTAssertTrue(isFolder.boolValue)
        XCTAssertTrue(store.keptAside().isEmpty)
    }

    func testADamagedFileIsKeptAsideAndTheCopyFromBeforeTheLastChangeLoads() throws {
        let store = store()
        let before = try mine()
        let after = try mine(low: 70)
        try store.save(before)
        try store.save(after)
        let damaged = Data("{\"rules\": [".utf8)
        try damaged.write(to: store.url)

        guard case .damaged(let keptAs?, let previous) = store.read() else { return XCTFail("expected damaged") }
        XCTAssertEqual(previous, before)
        XCTAssertEqual(try Data(contentsOf: keptAs), damaged)
        XCTAssertEqual(store.keptAside(), [keptAs])

        // Reading again (the next launch, before any save) still finds the copy, and says so.
        let startup = StoreStartup(store.read(), defaults: standard)
        XCTAssertEqual(startup.value, before)
        XCTAssertTrue(startup.canSave)
        XCTAssertEqual(startup.notice, .restoredPrevious)

        // Saving again leaves the damaged file where it was kept.
        try store.save(startup.value)
        XCTAssertEqual(store.load(), before)
        XCTAssertEqual(try Data(contentsOf: keptAs), damaged)
    }

    func testADamagedFileWithNoCopyStartsOverButIsKept() throws {
        let store = store(keepsPrevious: false)
        try Data("not json".utf8).write(to: store.url)
        let startup = StoreStartup(store.read(), defaults: standard)
        XCTAssertEqual(startup.value, standard)
        XCTAssertEqual(startup.notice, .startedOver)
        XCTAssertEqual(store.keptAside().count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.previousURL.path))
    }

    func testOnlyACopyThatReadsIsKept() throws {
        let store = store()
        try Data("not json".utf8).write(to: store.url)
        try store.save(try mine())
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.previousURL.path))
        try store.save(standard)
        let previous = try JSONDecoder().decode(AlertRuleSet.self, from: Data(contentsOf: store.previousURL))
        XCTAssertEqual(previous, try mine())
    }

    func testDeleteRemovesTheCopies() throws {
        let store = store()
        try store.save(try mine())
        try store.save(standard)
        try Data("not json".utf8).write(to: store.url)
        _ = store.read()
        XCTAssertEqual(store.keptAside().count, 1)
        store.delete()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
        guard case .missing = store.read() else { return XCTFail("expected missing") }
    }
}
