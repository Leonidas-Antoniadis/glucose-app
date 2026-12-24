import SwiftUI
import UniformTypeIdentifiers
import GlucoseCore

/// Turns automatic backup on, or changes its password or folder.
struct AutoBackupSetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirm = ""
    @State private var folder: URL?
    @State private var folderName: String?
    @State private var choosingFolder = false
    @State private var working = false
    @State private var message: String?
    /// Screenshots only: a folder already chosen.
    var previewFolderName: String? = nil

    private var isChange: Bool { model.autoBackup.isOn }
    private var passwordReady: Bool {
        if isChange, password.isEmpty, confirm.isEmpty { return true }
        return password.count >= 8 && password == confirm
    }
    private var folderReady: Bool { folder != nil || previewFolderName != nil || isChange }
    private var shownFolder: String? {
        folderName ?? previewFolderName ?? (isChange ? model.autoBackup.folderName : nil)
    }

    var body: some View {
        Form {
            Section {
                SecureField(isChange ? "New password (empty keeps the current one)" : "Password (at least 8 characters)",
                            text: $password)
                SecureField("Same password again", text: $confirm)
                if !confirm.isEmpty, password != confirm {
                    Text("The passwords don't match.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Backup password")
            } footer: {
                Text("You need it to restore a backup, also on a new iPhone. Write it down: it can't be recovered. This iPhone keeps it in its Keychain so backups can run on their own.")
            }

            Section {
                Button {
                    choosingFolder = true
                } label: {
                    LabeledContent {
                        Text(shownFolder ?? "Choose…")
                    } label: {
                        Label("Folder", systemImage: "folder")
                    }
                }
                .disabled(working)
            } header: {
                Text("Where to save")
            } footer: {
                Text("Choose a folder in iCloud Drive, for example a new “Glucose backups” folder. Backups there stay safe if this iPhone is lost or Glucose is deleted.")
            }

            Section {
                Button {
                    save()
                } label: {
                    HStack {
                        Text(isChange ? "Save and back up now" : "Turn on and back up now")
                        if working {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(!passwordReady || !folderReady || working)
                if let message {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
            } footer: {
                Text("Then Glucose backs up every week and right after each app update, and keeps the newest \(AutoBackupPlan.kept) automatic backups in the folder. Each one is about 3 MB.")
            }
        }
        .navigationTitle("Automatic backup")
        .navigationBarTitleDisplayMode(.inline)
        // Leaving mid-way would leave the first backup half done.
        .navigationBarBackButtonHidden(working)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                folder = url
                folderName = BackupFolder.displayName(of: url)
            }
        }
    }

    private func save() {
        working = true
        message = nil
        Task {
            if let error = await model.turnOnAutoBackup(password: password, folder: folder) {
                message = error
            } else {
                dismiss()
            }
            working = false
        }
    }
}

/// The automatic backup's rows on the Backup screen: where, when, and what went wrong.
struct AutoBackupRows: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingOff = false

    var body: some View {
        let state = model.autoBackup
        if state.isOn {
            LabeledContent("Folder", value: state.folderName ?? "Chosen folder")
            LabeledContent("Last backup") {
                if model.autoBackupRunning {
                    Text("Backing up…")
                } else if let last = state.lastBackupAt {
                    Text(last.formatted(date: .abbreviated, time: .shortened))
                } else {
                    Text("Not yet")
                }
            }
            if let last = state.lastBackupAt {
                LabeledContent("Next backup") {
                    Text("By \(last.addingTimeInterval(AutoBackupPlan.interval).formatted(date: .abbreviated, time: .omitted)), or after an update")
                        .multilineTextAlignment(.trailing)
                }
            }
            if let error = state.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.red)
            }
            Button {
                Task { await model.backUpNow() }
            } label: {
                HStack {
                    Label("Back up now", systemImage: "arrow.clockwise")
                    if model.autoBackupRunning {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(model.autoBackupRunning)
            NavigationLink("Change password or folder") { AutoBackupSetupView() }
            Button("Turn off automatic backup", role: .destructive) { confirmingOff = true }
                .confirmationDialog("Turn off automatic backup?", isPresented: $confirmingOff, titleVisibility: .visible) {
                    Button("Turn off", role: .destructive) { model.turnOffAutoBackup() }
                } message: {
                    Text("The backups already in the folder stay there.")
                }
        } else {
            NavigationLink {
                AutoBackupSetupView()
            } label: {
                Label("Turn on automatic backup", systemImage: "clock.arrow.circlepath")
            }
        }
    }
}

/// On Home until automatic backup is on or dismissed.
struct AutoBackupOfferCard: View {
    @Environment(AppModel.self) private var model
    @State private var settingUp = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Back up automatically", systemImage: "clock.arrow.circlepath")
                .font(.headline)
                .foregroundStyle(.blue)
            Text("Your settings, alerts, sensor calibration and history, every week and right after each app update, to iCloud Drive or another folder you choose.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Set up") { settingUp = true }
                    .buttonStyle(.borderedProminent)
                Button("Not now") { model.dismissAutoBackupOffer() }
                    .buttonStyle(.bordered)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
        .sheet(isPresented: $settingUp) { AutoBackupSheet() }
    }
}

/// On Home when automatic backup hasn't worked for a week or more.
struct AutoBackupProblemCard: View {
    let problem: String
    @State private var fixing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Automatic backup isn't working", systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(RangePalette.warningText)
            Text(problem)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            Button("Check backup settings") { fixing = true }
                .buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
        .sheet(isPresented: $fixing) { AutoBackupSheet() }
    }
}

/// The setup in a sheet, from Home.
private struct AutoBackupSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AutoBackupSetupView()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
        }
    }
}
