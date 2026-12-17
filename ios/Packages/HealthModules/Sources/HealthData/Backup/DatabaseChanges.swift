// The cloud backup's change signal (HealthCore/CloudPace.swift): a commit
// that changed a row counts. Chosen over SQLite's own counters: `PRAGMA
// data_version` only sees other connections' commits and `total_changes`
// is per connection; a transaction observer sees every change through GRDB,
// whichever code wrote it. `local_meta` doesn't count: its rows are the
// phone's own stamps (the last Oura fetch, every open and every minute on
// screen), which would otherwise make every app switch a backup; they go up
// with the next real change. SQLite reports no row of a WITHOUT ROWID table
// (none today): a new one would need its own count.
import Foundation
import GRDB
import HealthCore

public final class DatabaseChanges: TransactionObserver, @unchecked Sendable {
  static let ignored = "local_meta"

  private let lock = NSLock()
  private let opened = UUID().uuidString
  private var commits = 0
  /// A counted row changed in the transaction now open (the writer's queue only).
  private var changed = false

  init() {}

  /// The writes so far, in this opening of the database.
  public var mark: ChangeMark { lock.withLock { ChangeMark(opened: opened, count: commits) } }

  public func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool { eventKind.tableName != Self.ignored }
  public func databaseDidChange(with event: DatabaseEvent) { changed = true }
  public func databaseDidCommit(_ db: Database) {
    if changed { count() }
    changed = false
  }
  public func databaseDidRollback(_ db: Database) { changed = false }

  /// A write the observer can't see (a restore through SQLite's backup).
  func count() { lock.withLock { commits += 1 } }
}
