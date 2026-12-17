// Settings → Backups (docs/local-first-plan.md steps 2 and 4, its Texts
// section): the cloud backup's line (without an account: Sign in to back up
// to the cloud automatically), the photo originals' download while it runs,
// the local backup file, its automatic update, Restore backup from file and
// the recovery code; and the red line at the top of every tab.
import HealthCore
import HealthData
import SwiftUI
import UniformTypeIdentifiers

/// The group just before Account; none in the demo.
struct BackupSection: View {
  let session: UserSession
  let backups: Backups
  @State private var picking = false
  @State private var now = Date()

  var body: some View {
    let status = backups.status
    let cloud = status.cloudLine(now: now)
    let signedIn = backups.account != nil
    SettingsCard {
      if signedIn {
        VStack(alignment: .leading, spacing: 8) {
          Text(cloud.text).foregroundStyle(cloud.failed ? Color.red : Color.primary)
          if cloud.failed {
            Button("Try again") { Task { await backups.now() } }
              .buttonStyle(.chip)
          }
        }
        .accessibilityIdentifier("settings.backup.cloud")
        DownloadRow(progress: backups.photos) { backups.downloadPhotos() }
      } else {
        NavigationLink("Sign in to back up to the cloud automatically") { SignInForm() }
          .accessibilityIdentifier("settings.backup.signIn")
      }
      VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 8) {
          Button(status.localAt == nil ? "Create local backup file" : "Update local backup file", action: update)
            .disabled(backups.writingFile)
            .accessibilityIdentifier("settings.backup.local")
          if backups.writingFile { ProgressView() }
        }
        if let line = status.localLine(now: now) { Text(line).font(.sm).foregroundStyle(.red) }
        if let refusal = backups.folderRefusal { Text(refusal).font(.sm).foregroundStyle(.red) }
        Text("Local file is not encrypted.").font(.xs).foregroundStyle(.secondary)
      }
      if status.localAt != nil {
        VStack(alignment: .leading, spacing: 2) {
          Picker("Update automatically", selection: Binding(get: { status.schedule }, set: backups.setSchedule)) {
            ForEach(BackupStatus.Schedule.allCases, id: \.self) { Text($0.label).tag($0) }
          }
          .accessibilityIdentifier("settings.backup.schedule")
          Text("Updated when you open the app.").font(.xs).foregroundStyle(.secondary)
        }
      }
      RestoreFileRow(session: session)
      if signedIn {
        NavigationLink("Recovery code") { RecoveryCodeView(backups: backups) }
          .accessibilityIdentifier("settings.backup.code")
      }
    } note: {
      if signedIn {
        Text(
          "Your backup is encrypted on this phone before it's sent. The app's server can't read it without your encryption key, which is kept in your iCloud Keychain. Progress photos are never sent from this phone."
        )
      }
    }
    .backupFolderPicker(isPresented: $picking, backups: backups)
    .onAppear { now = Date() }
  }

  /// The first time, or when the folder is gone: pick a folder in Files.
  private func update() {
    let s = backups.status
    if s.folder == nil || s.localFailure?.reason == .folderGone {
      picking = true
    } else {
      Task {
        if await backups.writeFile() == .folderGone { picking = true }
      }
    }
  }
}

/// Restore backup from file (step 4): a file picked in Files, checked, then
/// the question (text 11) with a red Restore. A refused file says why in
/// red, nothing replaced. Restored, the app opens anew on Today.
private struct RestoreFileRow: View {
  let session: UserSession
  @Environment(AppModel.self) private var model
  @State private var choosing = false
  @State private var busy = false
  @State private var checked: PickedBackup?
  @State private var refusal: String?

  struct PickedBackup: Identifiable {
    let id = UUID()
    let checked: Restore.Checked
    let date: Date
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 8) {
        Button("Restore backup from file") { choosing = true }
          .disabled(busy)
          .accessibilityIdentifier("settings.backup.restore")
        if busy { ProgressView() }
      }
      if let refusal { Text(refusal).font(.sm).foregroundStyle(.red) }
    }
    .fileImporter(isPresented: $choosing, allowedContentTypes: [.item]) { result in
      guard case .success(let file) = result else { return }
      check(file)
    }
    .confirmationDialog(
      checked.map { BackupStatus.restoreQuestion($0.date) } ?? "",
      // The picked backup is carried by the buttons: closing the dialog
      // clears it before a button's action runs.
      isPresented: Binding(get: { checked != nil }, set: { if !$0 { checked = nil } }), titleVisibility: .visible,
      presenting: checked
    ) { picked in
      Button("Restore", role: .destructive) { restore(picked) }
      Button("Cancel", role: .cancel) { picked.checked.discard() }
    }
  }

  private func check(_ file: URL) {
    busy = true
    refusal = nil
    Task {
      let date = Restore.fileDate(file) ?? Date()
      switch await model.checkFile(file) {
      case .success(let c): checked = PickedBackup(checked: c, date: date)
      case .failure(let r): refusal = r.text
      }
      busy = false
    }
  }

  private func restore(_ picked: PickedBackup) {
    busy = true
    Task {
      refusal = await model.install(picked.checked, into: session, fromCloud: false)
      busy = false
    }
  }
}

/// A one-time download (the photo originals, Oura's archive): "Downloading:
/// 120 of 4 000" while it comes, red with Try again when it stops; nothing
/// once it's all on the phone.
struct DownloadRow: View {
  let progress: PhotoDownload?
  let retry: () -> Void

  var body: some View {
    if let p = progress {
      if let reason = p.failed {
        VStack(alignment: .leading, spacing: 8) {
          Text(BackupStatus.downloadStopped(done: p.done, total: p.total, reason)).foregroundStyle(.red)
          Button("Try again", action: retry)
            .buttonStyle(.chip)
        }
      } else {
        HStack(spacing: 12) {
          ProgressView()
          Text(BackupStatus.downloading(done: p.done, total: p.total)).monospacedDigit().foregroundStyle(.secondary)
        }
      }
    }
  }
}

/// The recovery code on request: in groups of 4, Copy, and what it's for.
private struct RecoveryCodeView: View {
  let backups: Backups
  @State private var code: String?
  @State private var failed = false
  @State private var copied = false

  var body: some View {
    CardList {
      Section {
        if let code {
          Text(code)
            .font(.lg.monospaced())
            .textSelection(.enabled)
            .accessibilityLabel(code.map { String($0) }.joined(separator: " "))
            .accessibilityIdentifier("backup.code")
          Button(copied ? "Copied" : "Copy") {
            // The key itself: not to other devices, and gone after 10 minutes.
            UIPasteboard.general.setItems(
              [[UTType.plainText.identifier: code]],
              options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
            copied = true
          }
          .buttonStyle(.chip)
        } else if failed {
          Text("The code couldn't be read from the Keychain.").foregroundStyle(.red)
        }
      } footer: {
        CardFooter { Text("With this code a new phone can open your cloud backup if iCloud Keychain is off.") }
      }
    }
    .inlineTitle("Recovery code")
    .task {
      do {
        code = try backups.recoveryCode()
      } catch {
        failed = true
      }
    }
  }
}

/// The red line at the top of every tab: a day without a cloud backup, or
/// a failed automatic local backup, with Try again (where Not saved is).
/// A folder that's gone: Try again opens the folder picker.
struct BackupFailureRow: View {
  let backups: Backups
  @State private var picking = false

  var body: some View {
    if let line = backups.status.tabLine(now: Date()) {
      Section {
        VStack(alignment: .leading, spacing: 8) {
          Text(line)
          Button("Try again", action: retry)
            .buttonStyle(.chip)
        }
        .foregroundStyle(.red)
        .backupFolderPicker(isPresented: $picking, backups: backups)
      }
    }
  }

  private func retry() {
    let local = backups.status.localFailure
    if local?.automatic == true, local?.reason == .folderGone {
      picking = true
      return
    }
    Task {
      if local?.automatic == true { await backups.writeFile(automatic: true) }
      if backups.status.cloudFailure != nil { await backups.now() }
    }
  }
}

extension View {
  /// Files' folder picker for the local backup file; the chosen folder is
  /// written to at once.
  fileprivate func backupFolderPicker(isPresented: Binding<Bool>, backups: Backups) -> some View {
    fileImporter(isPresented: isPresented, allowedContentTypes: [.folder]) { result in
      do {
        let bookmark = try LocalBackupFile.bookmark(try result.get())
        backups.folderRefusal = nil
        Task { await backups.writeFile(picked: bookmark) }
      } catch {
        // Said in the backup card, also after a pick from the tabs' red line (answer 11a).
        backups.folderRefusal = FailureLine.text("Couldn't use that folder", reason: error.localizedDescription)
      }
    }
  }
}
