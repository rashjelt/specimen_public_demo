// The cloud backup's key (docs/local-first-plan.md step 2): 256 bits made on
// the phone, one per account, in the Keychain item that iCloud Keychain
// syncs (no pop-up), so a new phone signed in to the same Apple account can
// open the backup; the recovery code (HealthCore/RecoveryCode.swift) for
// one that can't. The server only ever gets the sealed file.
import CryptoKit
import Foundation
import HealthCore
import Security

public enum BackupKey {
  static let service = "fi.rashjelt.health.backup-key"

  /// The account's key, made and saved the first time it's needed.
  public static func key(userId: String) throws -> SymmetricKey {
    if let key = try load(userId: userId) { return key }
    let made = SymmetricKey(size: .bits256)
    let bytes = made.withUnsafeBytes { Data($0) }
    var add = query(userId)
    add[kSecValueData as String] = bytes
    add[kSecAttrSynchronizable as String] = kCFBooleanTrue
    // Synced items can't be this-device-only; readable after the first unlock
    // so a backup can run when the app goes to the background.
    add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    let status = SecItemAdd(add as CFDictionary, nil)
    // Another call made it first (or iCloud Keychain brought it): use that one.
    if status == errSecDuplicateItem, let key = try load(userId: userId) { return key }
    guard status == errSecSuccess else { throw KeychainError(status: status) }
    return made
  }

  /// A key typed as the recovery code that opened the cloud backup: kept,
  /// so the next backups are sealed with it (any other one replaced). Never
  /// deletes first (audit-delete-all plan, finding 7): a failure leaves the
  /// old key, never none, and the caller installs nothing.
  public static func save(_ key: SymmetricKey, userId: String) throws {
    let data = key.withUnsafeBytes { Data($0) }
    var existing = query(userId)
    existing[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
    let update = { SecItemUpdate(existing as CFDictionary, [kSecValueData as String: data] as CFDictionary) }
    var status = update()
    if status == errSecItemNotFound {
      var add = query(userId)
      add[kSecValueData as String] = data
      add[kSecAttrSynchronizable as String] = kCFBooleanTrue
      add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
      status = SecItemAdd(add as CFDictionary, nil)
      // Made meanwhile (a backup's `key`, or iCloud Keychain brought one): over it.
      if status == errSecDuplicateItem { status = update() }
    }
    guard status == errSecSuccess else { throw KeychainError(status: status) }
  }

  /// The key if this phone has it (made here, or synced by iCloud Keychain).
  public static func load(userId: String) throws -> SymmetricKey? {
    var find = query(userId)
    find[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
    find[kSecReturnData as String] = kCFBooleanTrue
    find[kSecMatchLimit as String] = kSecMatchLimitOne
    var out: CFTypeRef?
    let status = SecItemCopyMatching(find as CFDictionary, &out)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess, let data = out as? Data, data.count == RecoveryCode.keyBytes else {
      throw KeychainError(status: status)
    }
    return SymmetricKey(data: data)
  }

  /// Settings → Backups → Recovery code: the key in groups of 4.
  public static func recoveryCode(userId: String) throws -> String {
    RecoveryCode.code(bytes(try key(userId: userId)))
  }

  static func bytes(_ key: SymmetricKey) -> [UInt8] { key.withUnsafeBytes { Array($0) } }

  /// Delete all my data: every account's key on this phone, and through
  /// iCloud Keychain on the person's other devices.
  public static func deleteAll() {
    let all: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
      kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
    ]
    SecItemDelete(all as CFDictionary)
  }

  private static func query(_ userId: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: userId]
  }
}

public struct KeychainError: Error, CustomStringConvertible {
  public let status: OSStatus
  public var description: String { "Keychain error \(status)" }
}

/// The sealed file: "HBK1", then the database compressed (LZFSE) and sealed
/// with AES-GCM (nonce, ciphertext, tag), so a changed or wrongly keyed file
/// can't open.
public enum BackupCrypto {
  static let magic = Data("HBK1".utf8)

  public static func seal(_ plain: Data, key: SymmetricKey) throws -> Data {
    let packed = try (plain as NSData).compressed(using: .lzfse) as Data
    guard let combined = try AES.GCM.seal(packed, using: key).combined else { throw BackupError("Couldn't seal the backup") }
    return magic + combined
  }

  /// The database inside; throws when the key doesn't open it.
  public static func open(_ sealed: Data, key: SymmetricKey) throws -> Data {
    guard sealed.prefix(magic.count) == magic else { throw BackupError("Not a backup file") }
    let box = try AES.GCM.SealedBox(combined: sealed.dropFirst(magic.count))
    let packed = try AES.GCM.open(box, using: key)
    return try (packed as NSData).decompressed(using: .lzfse) as Data
  }
}

public struct BackupError: Error, CustomStringConvertible, LocalizedError {
  public let description: String
  public init(_ description: String) { self.description = description }
  public var errorDescription: String? { description }
}
