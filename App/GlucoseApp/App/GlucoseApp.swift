import SwiftUI
import UIKit
import Observation
import UserNotifications
import GlucoseCore

@main
struct GlucoseApp: App {
    @State private var launcher = AppLauncher()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            if let model = launcher.model {
                RootView()
                    .environment(model)
                    .environment(model.sensor)
            } else {
                WaitingForUnlockView()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if let model = launcher.model {
                model.scenePhaseChanged(phase)
            } else {
                launcher.startIfUnlocked()
            }
        }
    }
}

/// Starts the app once its saved files can be opened. After a restart iOS keeps them closed until
/// the phone is unlocked once, and may start the app in the background before that (for
/// Bluetooth or a notification button). Starting then meant starting from standard settings in
/// the demo, and saving those over yours later. Now the app waits for the first unlock.
@MainActor
@Observable
final class AppLauncher {
    private(set) var model: AppModel?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    static let openAfterRestartID = "open-after-restart"

    init() {
        startIfUnlocked()
        guard model == nil else { return }
        // Until it starts, the app can't reach the sensor or sound alerts: ask to be opened.
        let content = UNMutableNotificationContent()
        content.title = "Open Glucose"
        content.body = "Your iPhone restarted. Unlock it and open Glucose once, so it reconnects to the sensor and alerts work again."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: Self.openAfterRestartID, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)))
        for name in [UIApplication.protectedDataDidBecomeAvailableNotification, UIApplication.didBecomeActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.startIfUnlocked() }
            })
        }
    }

    func startIfUnlocked() {
        guard model == nil, !AppStores.savedDataIsLocked else { return }
        model = AppModel()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.openAfterRestartID])
        center.removeDeliveredNotifications(withIdentifiers: [Self.openAfterRestartID])
    }
}

/// For the moment before the saved files open: in practice only right after a restart.
struct WaitingForUnlockView: View {
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("Unlock your iPhone to start Glucose")
                .font(.headline)
            Text("After a restart iOS keeps your saved settings closed until the first unlock.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let screen = ScreenshotMode.screen {
                ScreenshotScreen(name: screen)
            } else if model.settings.onboardingDone {
                MainTabs()
            } else {
                OnboardingView()
            }
        }
        // Behind the lock, VoiceOver mustn't read the screen either.
        .accessibilityHidden(model.isLocked)
        .overlay {
            if model.isLocked || model.privacyCover {
                LockView()
            }
        }
        .task { await model.start() }
        .onChange(of: model.settings) { model.settingsChanged() }
    }
}

/// Launch arguments used by CI to capture screenshots in the simulator:
/// `-screenshots` skips permission prompts, `-onboarding` shows first launch, `-tab N` opens a tab.
enum ScreenshotMode {
    static let arguments = ProcessInfo.processInfo.arguments
    static let isActive = arguments.contains("-screenshots")
    static let showsOnboarding = arguments.contains("-onboarding")

    /// `-screen NAME` opens a single screen (sensor, raw, packet, nfc, history, rule, add, battery, accuracy, guide, wear,
    /// bedtime, fingerstick, rulesleep, alertsasleep, lockalert, homealert,
    /// lockvolume, homevolume, storagenotice, storagenotices,
    /// backupoffer, autobackup, autobackupsetup).
    static var screen: String? {
        guard isActive, let index = arguments.firstIndex(of: "-screen"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static var tab: Int {
        guard let index = arguments.firstIndex(of: "-tab"), index + 1 < arguments.count else { return 0 }
        return Int(arguments[index + 1]) ?? 0
    }
}

struct MainTabs: View {
    @State private var selection = ScreenshotMode.tab

    var body: some View {
        TabView(selection: $selection) {
            HomeView()
                .tabItem { Label("Home", systemImage: "drop.fill") }
                .tag(0)
            ReportsView()
                .tabItem { Label("Reports", systemImage: "chart.bar.xaxis") }
                .tag(1)
            LogbookView()
                .tabItem { Label("Logbook", systemImage: "book") }
                .tag(2)
            AlertsView()
                .tabItem { Label("Alerts", systemImage: "bell.badge") }
                .tag(3)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(4)
        }
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThickMaterial).ignoresSafeArea()
                .accessibilityHidden(true)
            VStack(spacing: 16) {
                Image(systemName: "lock.fill").font(.system(size: 44))
                Text("Glucose is locked").font(.title2.bold())
                Button("Unlock") { Task { await model.unlock() } }
                    .buttonStyle(.borderedProminent)
            }
        }
        .accessibilityAddTraits(.isModal)
    }
}

/// Single screens for CI screenshots, filled with demo data.
struct ScreenshotScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(SensorConnection.self) private var sensor
    let name: String

    private static func withSleep(_ rule: AlertRule) -> AlertRule {
        var copy = rule
        copy.allowsSleep = true
        return copy
    }

    var body: some View {
        NavigationStack {
            switch name {
            case "sensor":
                SensorView()
            case "raw":
                RawDataView()
            case "packet":
                if let packet = sensor.packets.first {
                    PacketDetailView(record: packet, unit: model.unit)
                } else {
                    ProgressView()
                }
            case "nfc":
                if let read = sensor.nfcRecords.first {
                    NFCDetailView(record: read)
                } else {
                    ProgressView()
                }
            case "history":
                SensorHistoryView()
            case "rule":
                if let rule = model.settings.ruleSet.rules.first(where: { $0.name == "Lower" }) ?? model.settings.ruleSet.rules.first {
                    RuleEditorView(rule: rule)
                }
            case "battery":
                Form { BatteryAndLockScreenSections() }
                    .navigationTitle("Battery and Lock Screen")
                    .navigationBarTitleDisplayMode(.inline)
            case "add":
                AddLogEntryView(kind: .fastInsulin)
            case "fingerstick":
                // A meter value a little above the sensor's, with the example correction dose still working.
                if let latest = model.latest {
                    AddLogEntryView(kind: .bloodGlucose, amount: model.unit.format(mgdL: latest.mgdL + 18))
                } else {
                    ProgressView()
                }
            case "quick":
                QuickDoseSheet(type: .rapid) { _, _ in }
            case "accuracy":
                AccuracyView()
            case "guide":
                CalibrationGuideView()
            case "bedtime":
                ScrollView {
                    BedtimeCard().padding()
                }
                .navigationTitle("Glucose")
            case "wear":
                List {
                    SensorWearSection()
                    SignalSections()
                }
                .navigationTitle("Sensor")
            case "rulesleep":
                // The editor with Sleep 6 h turned on, as for a 75 low.
                if let rule = model.settings.ruleSet.rules.first(where: { $0.name == "Lower" }) ?? model.settings.ruleSet.rules.first {
                    RuleEditorView(rule: Self.withSleep(rule))
                }
            case "alertsasleep":
                AlertsView()
                    .task { model.sleepFirstHighAlertForScreenshot() }
            case "lockalert":
                LockScreenAlertPreview()
            case "homealert":
                HomeAlertPreview()
            case "lockvolume":
                LockScreenVolumePreview()
            case "homevolume":
                HomeScreenVolumePreview()
            case "storagenotice":
                // Home after a damaged settings file: the earlier copy was loaded.
                MainTabs()
                    .task { model.showStorageNoticeForScreenshot(.restoredPrevious) }
            case "storagenotices":
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        StorageNoticeCard(notice: .restoredPrevious)
                        StorageNoticeCard(notice: .startedOver)
                        StorageNoticeCard(notice: .notOpened)
                    }
                    .padding()
                }
                .navigationTitle("Settings messages")
            case "backupoffer":
                // Home after the update: the offer to back up automatically.
                MainTabs()
                    .task { model.showAutoBackupForScreenshot(on: false) }
            case "autobackup":
                BackupView()
                    .task { model.showAutoBackupForScreenshot(on: true) }
            case "autobackupsetup":
                AutoBackupSetupView(previewFolderName: "Glucose backups")
            default:
                MainTabs()
            }
        }
    }
}
