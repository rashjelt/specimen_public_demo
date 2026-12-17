import HealthCore
import HealthData
import SwiftUI

/// The last part of Settings, after the Account heading's rows (`SettingsForm`;
/// who is signed in is `AccountCard`): Restore defaults, Sign out, then Delete all my data (step 4).
/// The sheet (SettingsView) owns the sign-out question. In the demo:
/// Leave the demo (no question) in Sign out's place, no Restore
/// defaults or Delete all my data. "On this phone" (last sync, rows) and "Rows per table" were
/// removed 2026-11-16: the devices' sync shows under Oura and Apple Health.
struct AccountSections: View {
  let session: UserSession
  let askSignOut: () -> Void
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var confirmRestore = false
  @State private var restoreError: String?

  var body: some View {
    // Not in the demo: the phone's own settings (theme, Food's switches) are shared with it.
    if !session.isDemo {
      Section {
        Button("Restore defaults") { confirmRestore = true }
          .accessibilityIdentifier("settings.restoreDefaults")
      } footer: {
        if let restoreError { CardFooter { Text(restoreError).foregroundStyle(.red) } }
      }
      .confirmationDialog("Restore defaults?", isPresented: $confirmRestore, titleVisibility: .visible) {
        Button("Restore defaults", role: .destructive, action: restore)
      } message: {
        Text(
          "Every switch and choice in Settings goes back to how it started. Your profile, supplement lists, progress photo poses and schedule, connected devices and everything you've logged stay."
        )
      }
    }
    // A demo-only build (no server settings) can't leave its demo.
    if !(session.isDemo && model.demoOnly) {
      Section {
        if session.isDemo {
          Button("Leave the demo", role: .destructive) {
            dismiss()
            Task { await model.signOut() }
          }
        } else if session.account != nil {
          Button("Sign out", role: .destructive, action: askSignOut)
        }
      }
    }
    if !session.isDemo { DeleteAllSection(session: session) }
  }

  private func restore() {
    restoreError = nil
    do {
      try session.write { try $0.restoreDefaultSettings() }
      SettingsDefaults.resetOnThisPhone(demo: session.isDemo)
      session.gymFrequency = Today.gymGoal
      session.hardSetsOff = Muscles.hardSetsOffByDefault
      session.weeklyReviewOn = true
    } catch {
      restoreError = settingsFailure(error)
    }
  }
}

/// Settings → Account's screen: who is signed in, or what the demo is.
struct AccountCard: View {
  let session: UserSession
  @Environment(AppModel.self) private var model

  var body: some View {
    SettingsCard {
      if session.isDemo {
        Text(
          model.demoOverData
            ? "Demo with made-up data. Nothing you log leaves this phone, and your own data opens again the next time the app starts."
            : "Demo with made-up data. Nothing you log leaves this phone, and it starts over each time the app starts.")
      } else if let account = session.account {
        Text(account.email ?? account.id)
      }
    }
  }
}

/// Delete all my data (text 10): two questions, then the server's part
/// (signed in) and the phone's; a failed server part deletes nothing and
/// says so under the row. Done, the app is on the first screen.
private struct DeleteAllSection: View {
  let session: UserSession
  @Environment(AppModel.self) private var model
  @State private var first = false
  @State private var second = false
  @State private var deleting = false
  @State private var failure: String?

  var body: some View {
    Section {
      Button(role: .destructive) {
        failure = nil
        first = true
      } label: {
        HStack {
          Text(deleting ? "Deleting…" : "Delete all my data")
          if deleting { Spacer(); ProgressView() }
        }
      }
      .disabled(deleting)
      .accessibilityIdentifier("settings.deleteAll")
    } footer: {
      if let failure { CardFooter { Text(failure).foregroundStyle(.red) } }
    }
    .confirmationDialog(
      "Delete all your data? Everything on this phone and its Watch app goes, and when you're signed in, your cloud backup, your Oura connection and your account too. Local backup files you saved stay; delete them in Files.",
      isPresented: $first, titleVisibility: .visible
    ) {
      Button("Continue") { second = true }
    }
    .confirmationDialog("Delete everything? This can't be undone.", isPresented: $second, titleVisibility: .visible) {
      Button("Delete", role: .destructive, action: delete)
    }
  }

  private func delete() {
    deleting = true
    Task {
      switch await model.deleteAll(session) {
      case .done, .filesStayed: break
      case .failed(let reason): failure = BackupStatus.couldntDelete(reason)
      case .unfinished: failure = BackupStatus.couldntFinishDeleting
      case .signInAgain: failure = BackupStatus.deleteSignInAgain
      }
      deleting = false
    }
  }
}

/// The settings kept on this phone (UserDefaults), back to their defaults.
enum SettingsDefaults {
  static let phoneKeys = [
    FoodSettings.reviewFill, FoodSettings.reviewBarcode, FoodSettings.showSources, FoodSettings.ingredientCount, ZingSetting.onKey, ZingSetting.colorKey,
    ZingSetting.strengthKey, PhotoReminder.key, AppTheme.key, PhotoCameraSettings.timerKey,
  ]

  /// The demo keeps the real copy's photo reminder: it books none of its own.
  /// Every database's gym frequency, hard-set muscles and Last week review
  /// switch go (Delete all; Restore defaults sets the open one's again).
  static func resetOnThisPhone(_ defaults: UserDefaults = .standard, demo: Bool = false) {
    for key in phoneKeys where !(demo && key == PhotoReminder.key) { defaults.removeObject(forKey: key) }
    for key in defaults.dictionaryRepresentation().keys
    where key.hasPrefix(GymFrequency.prefix) || key.hasPrefix(HardSetMuscles.prefix)
      || key.hasPrefix(WeeklyReviewSetting.prefix)
    {
      defaults.removeObject(forKey: key)
    }
  }
}
