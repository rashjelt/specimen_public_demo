// Which records Apple Health still needs (step 1): the phone keeps a ledger
// of what it wrote (key, version, fingerprint, sync identifiers), and each
// pass compares it with what Specimen holds now. New or changed: written with a
// higher sync version, so Apple Health replaces the old samples; gone:
// deleted. Every change reaches Apple Health once, whether it was made on
// this phone or came down in a sync, and the first pass sends the past.
import Foundation

/// One line of the ledger: what Apple Health holds for a record.
public struct AppleHealthLedgerEntry: Sendable, Equatable {
  public let key: String
  public let version: Int64
  public let fingerprint: String
  /// Sync identifier → its type (quantity or correlation raw value).
  public let written: [String: String]

  public init(key: String, version: Int64, fingerprint: String, written: [String: String]) {
    self.key = key
    self.version = version
    self.fingerprint = fingerprint
    self.written = written
  }
}

public enum AppleHealthChange: Sendable, Equatable {
  /// Save `record` at `version`; `remove` are sync identifiers (→ type)
  /// written before that the record no longer has (a pulse cleared, a
  /// nutrient gone from the meal).
  case write(AppleHealthRecord, version: Int64, remove: [String: String])
  /// Delete everything written for this ledger key.
  case delete(key: String, written: [String: String])
}

public enum AppleHealthLedger {
  /// The version a write gets: never below the row's last change, always
  /// above the version written before (an edit within the same
  /// millisecond, or a change only the fingerprint sees, still replaces).
  public static func version(_ record: AppleHealthRecord, after old: AppleHealthLedgerEntry?) -> Int64 {
    max(record.updatedMs, (old?.version ?? 0) + 1)
  }

  /// What to send: new and changed records first (newest first, so today's
  /// log is in Apple Health before the past), then deletions.
  public static func changes(wanted: [AppleHealthRecord], ledger: [String: AppleHealthLedgerEntry]) -> [AppleHealthChange] {
    var writes: [AppleHealthChange] = []
    var keep = Set<String>()
    // Nothing to write (a log of only zeros): as if it were gone.
    for record in wanted.sorted(by: { $0.at > $1.at }) where !record.samples.isEmpty {
      let key = record.key
      keep.insert(key)
      let old = ledger[key]
      if let old, old.fingerprint == record.fingerprint { continue }
      let now = record.written
      let remove = (old?.written ?? [:]).filter { now[$0.key] == nil }
      writes.append(.write(record, version: version(record, after: old), remove: remove))
    }
    let deletes = ledger.values.filter { !keep.contains($0.key) }.sorted { $0.key < $1.key }.map {
      AppleHealthChange.delete(key: $0.key, written: $0.written)
    }
    return writes + deletes
  }
}
