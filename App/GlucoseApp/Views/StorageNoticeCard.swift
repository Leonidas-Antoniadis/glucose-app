import SwiftUI
import GlucoseCore

/// On Home when the saved settings weren't used as they were: what happened and what to check.
struct StorageNoticeCard: View {
    @Environment(AppModel.self) private var model
    let notice: StoreStartup<AppSettings>.Notice

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(RangePalette.warningText)
            Text(message)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Button("OK") { model.dismissStorageNotice() }
                .buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
    }

    private var title: String {
        switch notice {
        case .restoredPrevious: return "Settings restored from the earlier copy"
        case .startedOver: return "Your settings couldn't be read"
        case .notOpened: return "Your settings couldn't be opened"
        }
    }

    private var message: String {
        switch notice {
        case .restoredPrevious:
            return "The settings file couldn't be read, so Glucose loaded the copy saved before your last change. Check your alerts. The unreadable file is kept on the phone."
        case .startedOver:
            return "Glucose started with standard settings and kept the unreadable file on the phone. Set your alerts again, or restore a backup in Settings → Backup and restore."
        case .notOpened:
            return "Changes aren't saved for now, so your saved settings stay as they are. Close Glucose in the App Switcher and open it again."
        }
    }
}
