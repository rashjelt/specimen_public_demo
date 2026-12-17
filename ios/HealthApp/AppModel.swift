// Who is signed in, the phone's database and what follows a save. One
// AppModel for the app; a UserSession (UserSession.swift) lives while the phone's data is open,
// with an account or without one (local-first plan step 4), or from "Try out
// a demo of the app" to Leave the demo (docs/demo-mode-plan.md). Saves stay
// on the phone (step 3); with an account the server keeps the encrypted
// backup and the Oura sign-in, and the phone fetches Oura itself (step 5). Signing in, restore and Delete all my data:
// AccountFlow.swift.
import AppleHealth
import Foundation
import HealthCore
import HealthData
import Network
import Observation

@Observable final class AppModel {
  enum Phase {
    /// The first screen: with an account, without one, or the demo (text 4).
    case firstScreen
    /// The demo's year is being made: from the button (its spinner shows)
    /// or at an app start in the demo (a screen of its own).
    case makingDemo(fromButton: Bool)
    /// The app on the phone's data, with or without an account, or the demo.
    case open(UserSession)
    /// A database change didn't run: the app opens on its message.
    case changeFailed
    /// The phone's data couldn't be opened: its message, why, and Try again
    /// (answer 6a, AccountFlow.swift).
    case openFailed(reason: String, retry: OpenRetry)
  }

  var phase: Phase = .firstScreen {
    didSet { if case .firstScreen = phase {} else { deleteFilesStayed = false } }
  }
  /// Why the demo couldn't be made, shown under its button; in a demo-only
  /// build on the screen that takes the first screen's place.
  private(set) var demoError: String?
  /// The demo was opened from Settings over the phone's data: Leave the demo reopens the data.
  private(set) var demoOverData = false
  /// Why the demo from Settings couldn't be made: an alert over the reopened data.
  var demoFailure: String?
  /// Signing in found a backup in the account and the phone has data: the
  /// question (the backup's date) until it's answered. Nothing is uploaded meanwhile.
  var signInQuestion: Date?
  /// That backup's date, for asking again after a restore that couldn't run.
  var backupDate: Date?
  /// A cloud backup the Keychain's key can't open: the recovery code screen.
  var needsCode: CloudBackupToOpen?
  /// Signing in: the account's backup is being put on the phone.
  var restoringCloud = false
  /// Why the account's backup couldn't be put on the phone: an alert over
  /// the tabs (after the sign-in question), or under the Sign in form.
  var restoreFailure: String?
  var signInFailure: String?
  /// Delete all removed the account but some of the phone's folders stayed:
  /// said on the first screen until it's left.
  var deleteFilesStayed = false
  /// nil in a build with no server settings: no account, only the demo.
  let remote: SupabaseRemote?
  var hasServer: Bool { remote != nil }
  /// A build with no server settings (the public repo's): it opens the demo
  /// and never leaves it, so there is no first screen and no Leave the demo.
  var demoOnly: Bool { !hasServer }

  init(config: RemoteConfig?) {
    remote = config.map(SupabaseRemote.init)
    open(start(demoKept: DemoStart.on))
  }

  private func start(demoKept: Bool) -> AppStart {
    AppStart.choose(
      hasServer: hasServer, demoKept: demoKept, hasSavedUser: remote?.savedUser != nil, noAccountChosen: NoAccount.chosen)
  }

  /// The phone's data as an app start opens it: the saved account's (offline
  /// too), without one if that was chosen, else the first screen.
  func openSaved() { open(start(demoKept: false)) }

  private func open(_ start: AppStart) {
    switch start {
    case .demo: startDemo(fromButton: false)
    case .account:
      guard let user = remote?.savedUser, let session = openAndShow(account: user) else { return }
      session.backups?.adoptBackupsBeforeStep4()
      Task { await settle(session, latest: nil) }
    case .noAccount: openAndShow(account: nil)
    case .firstScreen: phase = .firstScreen
    }
  }

  /// Opens the phone's data, with the account or without one; throws why it
  /// couldn't, for the caller to show (`openFailed`, AccountFlow.swift).
  func open(account: SignedInUser?) throws -> UserSession {
    try UserSession(account: account, remote: account == nil ? nil : remote)
  }

  /// "Use without an account", kept for the next app starts.
  func useWithoutAccount() {
    NoAccount.chosen = true
    openAndShow(account: nil)
  }

  /// Stops reading and forgets the account; the phone's data stays (step
  /// 3) and the app goes on without an account, backups to the cloud
  /// stopped until the next sign-in. In the demo: Leave the demo, its folder
  /// deleted, back to the first screen.
  func signOut() async {
    guard case .open(let session) = phase else { return }
    // A demo-only build has nothing to go back to.
    if session.isDemo && demoOnly { return }
    session.close()
    if session.isDemo {
      DemoStart.on = false
      if demoOverData {
        demoOverData = false
        openSaved()
      } else {
        phase = .firstScreen
      }
      return
    }
    await remote?.signOut()
    useWithoutAccount()
  }

  /// Makes the demo's year off the main thread (a few seconds), then
  /// opens it. From the button it is kept for the next app starts, each
  /// of which starts it over.
  func startDemo(fromButton: Bool) {
    phase = .makingDemo(fromButton: fromButton)
    demoError = nil
    makeDemo(fromButton: fromButton)
  }

  /// Settings → Developer: the demo over the phone's data, until Leave the
  /// demo or the app closes (not kept for the next start, which opens the
  /// data). Not while a sign-in or restore question is open.
  func enterDemo() {
    guard canEnterDemo, case .open(let session) = phase, !session.isDemo else { return }
    session.close()
    demoOverData = true
    phase = .makingDemo(fromButton: false)
    makeDemo(fromButton: false)
  }

  var canEnterDemo: Bool { signInQuestion == nil && needsCode == nil && !restoringCloud }

  private func makeDemo(fromButton: Bool) {
    Task {
      do {
        let session = try await Task.detached(priority: .userInitiated) {
          guard let path = Bundle.main.path(forResource: "FoodTables", ofType: "sqlite") else {
            throw DemoError(description: "the food tables aren't in this build")
          }
          return try Demo.make(foodTables: try FoodTablesFile(path: path), now: DemoStart.now())
        }.value
        // Kept for the next app starts; SPECIMEN_DEMO's isn't, so a launch without it opens the real copy.
        if fromButton { DemoStart.on = true }
        // Each demo starts at her gym days a week and the hard sets' defaults.
        UserDefaults.standard.set(Demo.gymDaysPerWeek, forKey: GymFrequency.key(Demo.userId))
        UserDefaults.standard.removeObject(forKey: HardSetMuscles.key(Demo.userId))
        phase = .open(try UserSession(demo: session))
      } catch {
        DemoStart.on = false
        let reason = error.localizedDescription
        let message = "The demo couldn't be made: \(reason.hasSuffix(".") ? String(reason.dropLast()) : reason)."
        if demoOverData {
          demoOverData = false
          demoFailure = message
          openSaved()
        } else {
          // A demo-only build's screen has the title itself: the reason alone.
          demoError = demoOnly ? reason.prefix(1).uppercased() + reason.dropFirst() + (reason.hasSuffix(".") ? "" : ".") : message
          phase = .firstScreen
        }
      }
    }
  }
}

/// "Use without an account" was chosen (or the account signed out): the
/// app opens on the phone's data without the first screen.
enum NoAccount {
  static let key = "account.none"

  static var chosen: Bool {
    get { UserDefaults.standard.bool(forKey: key) }
    set { UserDefaults.standard.set(newValue, forKey: key) }
  }
}

/// Settings → Gym → Gym frequency, kept on this phone per database (UserDefaults).
enum GymFrequency {
  static let prefix = "gym.frequency."
  static func key(_ userId: String) -> String { prefix + userId }

  /// The kept frequency, else (none, or one outside the choices) Today.gymGoal.
  static func stored(_ userId: String, _ defaults: UserDefaults = .standard) -> Int {
    (defaults.object(forKey: key(userId)) as? Int).flatMap { Today.gymFrequencies.contains($0) ? $0 : nil } ?? Today.gymGoal
  }
}
