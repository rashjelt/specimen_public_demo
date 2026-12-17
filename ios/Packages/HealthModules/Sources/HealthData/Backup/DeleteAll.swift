// Delete all my data (docs/local-first-plan.md step 4, text 10): when signed
// in, first the server's part (the Oura function's `delete-account`: the
// account, its tables, its Oura connection, its files in `backups` and
// `progress-photos`); only when the server says it's done, the phone's: the
// database, the photos, `Pre-change copies/`, the copy a restore keeps, the
// backup status with the folder bookmark (all in the phone's folder), the
// demo's folder, sealed files waiting for upload and the Keychain items.
// Local backup files the person saved stay (they're outside the app).
// docs/audit-delete-all-plan.md step 2: "sent" is kept in the Keychain with
// the token before the request leaves, and a refused sign-in renewal is
// settled by the server's `account-gone`, never read as "account gone".
import Foundation
import HealthCore
import Security

public enum DeleteAll {
  public enum Outcome: Equatable, Sendable {
    case done
    /// Done, but some of the phone's folders couldn't be removed.
    case filesStayed
    /// The request never reached the server: nothing was deleted.
    case failed(BackupStatus.Reason)
    /// The server's part didn't finish (it may have started); the phone's data stays.
    case unfinished
    /// The sign-in ended and the account is still there: sign in again, then delete.
    case signInAgain
  }

  /// The request never left the phone, so nothing on the server was deleted.
  public struct NotSent: Error, Equatable {
    public let reason: BackupStatus.Reason
    public init(reason: BackupStatus.Reason) { self.reason = reason }
  }

  /// The sign-in couldn't be renewed and the server says the account is still there.
  public struct SignInAgain: Error, Equatable {
    public init() {}
  }

  /// `server`: nil without an account. `phone` runs only after it worked and
  /// returns the folders that stayed.
  public static func run(
    isolation: isolated (any Actor)? = #isolation, server: (@Sendable () async throws -> Void)?, phone: () async -> [URL]
  ) async -> Outcome {
    if let server {
      do { try await server() } catch let notSent as NotSent { return .failed(notSent.reason) } catch is SignInAgain {
        return .signInAgain
      } catch { return .unfinished }
    }
    return await phone().isEmpty ? .done : .filesStayed
  }

  /// The server's part with the pending mark (`SupabaseRemote.deleteAccount`).
  /// The token an earlier try kept: a renewal refused now may mean the account
  /// is gone or only the session ended (supabase-swift drops the stored
  /// session either way), so the server is asked with it. Keyed by the app's
  /// own account id for the same reason. `accountGone`: the server's answer,
  /// nil without one.
  public static func serverPart(
    account: String, pending: Pending, token: () async throws -> String, send: (String) async throws -> Void,
    accountGone: (String) async -> Bool?, wait: (_ attempt: Int) async -> Void
  ) async throws {
    let kept = pending.load(account)
    let fresh: String
    do {
      fresh = try await token()
    } catch {
      try await afterTokenFailure(error, kept: kept, accountGone: accountGone)
      pending.clear(account)
      return
    }
    // Kept before anything leaves; a phone that can't keep it doesn't send.
    do { try pending.save(account, fresh) } catch { throw NotSent(reason: .keepFailed) }
    do {
      try await untilDone(
        sentBefore: kept != nil, send: { try await send(fresh) }, accountGone: { await accountGone(fresh) == true }, wait: wait)
    } catch let notSent as NotSent {
      // Only the first try's "nothing left the phone".
      pending.clear(account)
      throw notSent
    }
    pending.clear(account)
  }

  /// The server's part, sent until it's done: up to 3 times, and after each
  /// failure the account looked up, since a request the phone stopped
  /// waiting for may have finished on the server (then a new one is refused).
  /// Throws `NotSent` only when the first try never left the phone and no
  /// earlier Delete all sent one (`sentBefore`).
  public static func untilDone(
    sentBefore: Bool = false, send: () async throws -> Void, accountGone: () async -> Bool, wait: (_ attempt: Int) async -> Void
  ) async throws {
    for attempt in 1...3 {
      do {
        try await send()
        return
      } catch {
        if attempt == 1, !sentBefore, neverSent(error) { throw NotSent(reason: .offline) }
        if await accountGone() { return }
        if attempt == 3 { throw error }
        await wait(attempt)
      }
    }
  }

  /// The sign-in token couldn't be had (renewed). `kept`: the token an earlier
  /// Delete all kept before sending (nil: none was sent from this phone, so
  /// nothing was deleted). supabase-swift reports a deleted account and an
  /// ended session as the same refusal, so with a kept token the server is
  /// asked (`accountGone`: true gone, false still there, nil no answer).
  /// Returns only when the account is gone: the phone's part runs.
  public static func afterTokenFailure(_ error: Error, kept: String?, accountGone: (String) async -> Bool?) async throws {
    guard let kept else { throw NotSent(reason: error is URLError ? .offline : .refused) }
    // Offline: the server can't be asked either.
    if error is URLError { throw error }
    switch await accountGone(kept) {
    case true?: return
    case false?: throw SignInAgain()
    case nil: throw error
    }
  }

  /// Errors that come before anything reaches the server.
  static func neverSent(_ error: Error) -> Bool {
    guard let url = error as? URLError else { return false }
    return [.notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff]
      .contains(url.code)
  }

  /// The phone's part; the folders that stayed. `base`: Application Support;
  /// `caches`: the caches folder; `keychain`: deletes the Keychain items.
  @discardableResult
  public static func phone(base: URL, caches: URL, keychain: () -> Void) -> [URL] {
    let fm = FileManager.default
    var stayed: [URL] = []
    for folder in [
      base.appendingPathComponent(LocalDatabase.phoneFolderName, isDirectory: true),
      base.appendingPathComponent("Users", isDirectory: true),
      caches.appendingPathComponent(CloudBackup.uploadsName, isDirectory: true),
    ] {
      do { try fm.removeItem(at: folder) } catch { if fm.fileExists(atPath: folder.path) { stayed.append(folder) } }
    }
    keychain()
    return stayed
  }

  /// The phone's part on this phone; the folders that stayed.
  public static func phone() -> [URL] {
    let keychain = {
      BackupKey.deleteAll()
      Pending.keychain.deleteAll()
    }
    guard
      let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false),
      let caches = try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
    else {
      keychain()
      return []
    }
    return phone(base: base, caches: caches, keychain: keychain)
  }

  /// The pending mark: the token a Delete all is sent with, kept before it
  /// leaves (so a send cut off can still be asked about), cleared once the
  /// server's part is settled. A Keychain item of its own, this phone only.
  public struct Pending: Sendable {
    public var load: @Sendable (_ account: String) -> String?
    public var save: @Sendable (_ account: String, _ token: String) throws -> Void
    public var clear: @Sendable (_ account: String) -> Void
    public var deleteAll: @Sendable () -> Void

    public init(
      load: @escaping @Sendable (String) -> String?, save: @escaping @Sendable (String, String) throws -> Void,
      clear: @escaping @Sendable (String) -> Void, deleteAll: @escaping @Sendable () -> Void = {}
    ) {
      self.load = load
      self.save = save
      self.clear = clear
      self.deleteAll = deleteAll
    }

    static let service = "fi.rashjelt.health.delete-all"

    public static let keychain = Pending(
      load: { account in
        var find = query(account)
        find[kSecReturnData as String] = kCFBooleanTrue
        find[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(find as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
      },
      save: { account, token in
        let data = Data(token.utf8)
        var status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
          var add = query(account)
          add[kSecValueData as String] = data
          add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
          status = SecItemAdd(add as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
      },
      clear: { account in SecItemDelete(query(account) as CFDictionary) },
      deleteAll: {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
      })

    private static func query(_ account: String) -> [String: Any] {
      [
        kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account,
        kSecAttrSynchronizable as String: kCFBooleanFalse!,
      ]
    }
  }
}
