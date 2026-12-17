// Signing in, restore and Delete all my data (docs/local-first-plan.md step
// 4). Signing in to an account that has a cloud backup: on a phone with data
// the question (keep the phone's data, or use the backup); on an empty phone
// the backup is put on it before anything shows. Nothing is uploaded until
// that's settled (`Backups.own`). A restore is checked before anything is
// replaced and keeps the phone's database as a copy
// (HealthData/Backup/Restore.swift).
import CryptoKit
import Foundation
import HealthCore
import HealthData
import UIKit
import UserNotifications

/// What the "couldn't open its data" screen's Try again opens: what an app
/// start would (the saved account, or the data without one), or a restored
/// database (its cloud backups taken over again when it came from the cloud).
enum OpenRetry {
  case saved
  case restored(SignedInUser?, fromCloud: Bool)
}

/// A cloud backup waiting for its recovery code.
struct CloudBackupToOpen: Identifiable {
  let id = UUID()
  let session: UserSession
  let sealed: Data
}

extension AppModel {
  // MARK: - Signing in

  /// Signs in, then settles whose data the phone keeps. Throws (and stays
  /// signed out) when the account's backup can't be looked up: nothing may be
  /// uploaded over a backup the phone hasn't seen.
  func signIn(email: String, password: String) async throws {
    guard let remote else { return }
    let user = try await remote.signIn(email: email, password: password)
    let latest: Date?
    do {
      latest = try await remote.cloudTransport(userId: user.id) { true }.latest()
    } catch {
      await remote.signOut()
      throw error
    }
    let session: UserSession
    do {
      session = try open(account: user)
    } catch {
      // Signed out again, the line under the form; whatever showed stays.
      if openFailed(error, signingIn: true, retry: .saved) { await remote.signOut() }
      return
    }
    // After the open: a failed sign-in from Settings keeps the data without an account at the next start.
    NoAccount.chosen = false
    // An empty phone and a backup: the backup goes on it before anything shows.
    if latest == nil || session.hasData() { show(session) }
    await settle(session, latest: .some(latest))
  }

  /// Shows a session, closing the one it replaces.
  func show(_ session: UserSession) {
    if case .open(let old) = phase, old !== session { old.close() }
    phase = .open(session)
  }

  /// Whose data the phone keeps for the signed-in account: already settled,
  /// no backup there (the phone's goes up), the question, or the backup put
  /// on an empty phone. `known`: the backup's date if already looked up.
  func settle(_ session: UserSession, latest known: Date??) async {
    guard let backups = session.backups, let transport = backups.transport, !backups.owned else { return }
    let latest: Date?
    if let known {
      latest = known
    } else {
      // At an app start: offline, it's asked again at the next start.
      guard let looked = try? await transport.latest() else { return }
      latest = looked
    }
    guard let latest else {
      backups.own()
      return
    }
    backupDate = latest
    if session.hasData() {
      signInQuestion = latest
    } else {
      await useCloudBackup(session)
    }
  }

  /// "Use the backup": the cloud file opened with the Keychain's key, else
  /// the recovery code screen.
  func useCloudBackup(_ session: UserSession) async {
    signInQuestion = nil
    guard let account = session.account, let transport = session.backups?.transport else { return }
    restoringCloud = true
    defer { restoringCloud = false }
    let sealed: Data
    do {
      sealed = try await transport.download()
    } catch {
      return failed(session, CloudBackup.downloadFailed(error))
    }
    guard let key = try? BackupKey.load(userId: account.id) else {
      needsCode = CloudBackupToOpen(session: session, sealed: sealed)
      return
    }
    do {
      let checked = try await Task.detached { try Restore.check(sealed: sealed, key: key) }.value
      if let why = await install(checked, into: session) { failed(session, why) }
    } catch Restore.Refusal.wrongCode {
      needsCode = CloudBackupToOpen(session: session, sealed: sealed)
    } catch {
      failed(session, (error as? Restore.Refusal)?.text ?? Restore.couldntInstall)
    }
  }

  /// The recovery code screen's Restore: nil when it opened the backup, else why not.
  func openWithCode(_ code: String) async -> String? {
    guard let pending = needsCode else { return nil }
    guard let bytes = RecoveryCode.key(code) else { return Restore.Refusal.wrongCode.text }
    let key = SymmetricKey(data: bytes)
    let checked: Restore.Checked
    do {
      checked = try await Task.detached { try Restore.check(sealed: pending.sealed, key: key) }.value
    } catch {
      return (error as? Restore.Refusal)?.text ?? Restore.couldntInstall
    }
    // Kept before anything is replaced: a backup installed without its key
    // would be sealed next with a new one the written-down code can't open.
    guard let account = pending.session.account, (try? BackupKey.save(key, userId: account.id)) != nil else {
      checked.discard()
      return BackupStatus.codeNotKept
    }
    needsCode = nil
    if let why = await install(checked, into: pending.session) { failed(pending.session, why) }
    return nil
  }

  /// The recovery code screen's Cancel: signed out again, nothing replaced or uploaded.
  func cancelCode() async {
    guard let pending = needsCode else { return }
    needsCode = nil
    await remote?.signOut()
    if isOpen(pending.session) {
      // The phone's data was showing (the question): it stays, without the account.
      useWithoutAccount()
    } else {
      pending.session.close()
    }
  }

  /// "Keep this phone's data": it goes up over the account's backup.
  func keepPhoneData(_ session: UserSession) {
    signInQuestion = nil
    session.backups?.own()
  }

  func isOpen(_ session: UserSession) -> Bool {
    if case .open(let s) = phase { return s === session }
    return false
  }

  /// A cloud restore that couldn't run: said, and on a phone with data the
  /// question asked again (its data can still be kept); else signed out.
  private func failed(_ session: UserSession, _ why: String) {
    if isOpen(session) {
      restoreFailure = why
    } else {
      signInFailure = why
      session.close()
      Task { await remote?.signOut() }
    }
  }

  // MARK: - Restore

  /// Restore backup from file: the file checked (off the main thread).
  func checkFile(_ file: URL) async -> Result<Restore.Checked, Restore.Refusal> {
    await Task.detached(priority: .userInitiated) {
      do { return .success(try Restore.check(archive: file)) } catch let refusal as Restore.Refusal {
        return .failure(refusal)
      } catch {
        return .failure(.notABackup)
      }
    }.value
  }

  /// Puts a checked backup on the phone (its database kept as a copy
  /// first), then opens it anew; nil when it worked, else why not (nothing
  /// replaced). From the cloud: the phone backs up to the account from now
  /// on (a typed recovery code's key was kept before, `openWithCode`).
  @discardableResult
  func install(_ checked: Restore.Checked, into session: UserSession, fromCloud: Bool = true) async -> String? {
    defer { checked.discard() }
    let database = session.database
    do {
      let folder = try Restore.phoneFolder()
      try await Task.detached(priority: .userInitiated) { try Restore.install(checked, into: database, folder: folder) }.value
    } catch {
      return Restore.couldntInstall
    }
    let account = session.account
    session.close()
    reopenRestored(account, fromCloud: fromCloud)
    return nil
  }

  /// The restored database opened anew; one that won't open shows its
  /// screen, whose Try again comes back here.
  private func reopenRestored(_ account: SignedInUser?, fromCloud: Bool) {
    do {
      let reopened = try open(account: account)
      show(reopened)
      if fromCloud { reopened.backups?.own() }
    } catch {
      // Its session was closed, whatever else shows (a sign-in from Settings).
      openFailed(error, shown: .closedData, retry: .restored(account, fromCloud: fromCloud))
    }
  }

  // MARK: - The phone's data won't open (audit-save-failures plan step 4, answer 6a)

  /// Opens and shows the phone's data; nil when it couldn't (said, `openFailed`).
  @discardableResult
  func openAndShow(account: SignedInUser?) -> UserSession? {
    do {
      let session = try open(account: account)
      show(session)
      return session
    } catch {
      openFailed(error, retry: .saved)
      return nil
    }
  }

  /// Says why the phone's data couldn't be opened: a database change on its
  /// own message, else `AppStart.afterOpenFailure`'s screen or, signing in,
  /// the line under the Sign in form. True when it's the line. The screen
  /// closes the session it replaces.
  @discardableResult
  func openFailed(_ error: Error, signingIn: Bool = false, shown: AppStart.Shown? = nil, retry: OpenRetry) -> Bool {
    if error is LocalDatabase.ChangeFailed {
      replaceShown(with: .changeFailed)
      return false
    }
    switch AppStart.afterOpenFailure(signingIn: signingIn, shown: shown ?? shownNow, reason: error.localizedDescription) {
    case .signInLine(let line):
      signInFailure = line
      return true
    case .screen(let reason):
      replaceShown(with: .openFailed(reason: reason, retry: retry))
      return false
    }
  }

  /// The screen's Try again: the same open once more.
  func tryOpenAgain() {
    guard case .openFailed(_, let retry) = phase else { return }
    switch retry {
    case .saved: openSaved()
    case .restored(let account, let fromCloud): reopenRestored(account, fromCloud: fromCloud)
    }
  }

  private var shownNow: AppStart.Shown {
    guard case .open(let session) = phase else { return .nothing }
    return session.closed ? .closedData : .data
  }

  private func replaceShown(with next: Phase) {
    if case .open(let session) = phase, !session.closed { session.close() }
    phase = next
  }

  // MARK: - Delete all my data

  /// The server's part first when signed in, then the phone's; back to the
  /// first screen. A failed server part deletes nothing. Runs as a
  /// background task, so leaving the app doesn't cut it; backups and
  /// downloads are paused first and go on again when the server's part fails.
  func deleteAll(_ session: UserSession) async -> DeleteAll.Outcome {
    var task = UIBackgroundTaskIdentifier.invalid
    task = UIApplication.shared.beginBackgroundTask(withName: "Delete all") { UIApplication.shared.endBackgroundTask(task) }
    defer { UIApplication.shared.endBackgroundTask(task) }
    let accountId = session.account?.id
    let server: (@Sendable () async throws -> Void)? = accountId.flatMap { id in
      remote.map { remote in { @Sendable in try await remote.deleteAccount(account: id) } }
    }
    await session.backups?.pause()
    let outcome = await DeleteAll.run(server: server) {
      await session.closeAndWait()
      let stayed = DeleteAll.phone()
      SettingsDefaults.resetOnThisPhone()
      // The Watch's copy goes too: its snapshot and the workouts begun before now.
      WatchLink.shared.deleteAllRan()
      NoAccount.chosen = false
      UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
      return stayed
    }
    switch outcome {
    case .done, .filesStayed:
      await remote?.signOut()
      deleteFilesStayed = outcome == .filesStayed
      phase = .firstScreen
    case .failed, .unfinished, .signInAgain:
      session.backups?.resume()
    }
    return outcome
  }
}

extension CloudBackup {
  /// The cloud backup couldn't be fetched: why, in the backups' words.
  static func downloadFailed(_ error: Error) -> String {
    let reason: BackupStatus.Reason =
      error is URLError ? .offline : ((error as? CloudHTTPError).map { (500..<600).contains($0.status) ? .server : .refused } ?? .server)
    return "The backup couldn't be downloaded: \(reason.text)."
  }
}
