// Apple Health for Specimen (docs/apple-health-plan.md, steps 1 and 3): the
// phone's only HealthKit code (the Watch's is ios/HealthWatch/WorkoutRun.swift,
// its workout recording). Four entry points: `connect()` asks to write
// blood pressure and food and to read the Watch's workouts and readings,
// `writeChanges()` sends what changed since the last write, `importWatch()`
// saves new Watch data (AppleHealthWatch.swift), and the status Settings
// shows. What to send comes from
// `LocalDatabase.appleHealthChanges()` (HealthCore's map and ledger), so
// every change reaches Apple Health once, and the first connect sends the
// past.
import Foundation
import HealthCore
import HealthData
import HealthKit
import Observation

@MainActor @Observable public final class AppleHealth {
  /// Connect Apple Health was tapped on this phone. Apple Health doesn't
  /// say whether you then allowed it, so this isn't "connected".
  public private(set) var asked: Bool
  /// When Specimen last wrote to (or deleted from) Apple Health; nil before.
  public private(set) var lastWritten: Date?
  /// Why the last pass stopped (kept until one succeeds).
  public private(set) var problem: String?
  /// Apple's sheet has types it hasn't asked about yet (step 3 added the
  /// Watch's), so Settings offers Connect Apple Health again.
  public private(set) var needsAsking = false
  /// The newest Watch sample saved: when, and which Watch.
  public private(set) var watch: WatchLatest?
  /// Why the last Watch import stopped (kept until one succeeds).
  public private(set) var watchProblem: String?

  private let database: LocalDatabase
  private let store = HKHealthStore()
  private var writing = false
  private var again = false
  private var importing = false

  public init(database: LocalDatabase) {
    self.database = database
    asked = (try? database.appleHealthConnected()) ?? false
    lastWritten = try? database.appleHealthWrittenAt()
    watch = try? database.watchLatest()
  }

  /// Whether this device has Apple Health (an iPhone does, an iPad may not).
  public static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

  /// Shows Apple's permission sheet for the types Specimen writes, then sends
  /// everything not written yet.
  public func connect() async {
    guard Self.isAvailable else {
      problem = "Apple Health isn't available on this device."
      return
    }
    do {
      try await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
      try database.setAppleHealthConnected()
      asked = true
      needsAsking = false
      problem = nil
    } catch {
      problem = "Couldn't connect Apple Health: \(error.localizedDescription)"
      return
    }
    await writeChanges()
    await importWatch()
  }

  /// Whether Apple's sheet has types to ask about (it never says whether
  /// reading was allowed, only whether it was asked).
  public func refreshStatus() async {
    guard Self.isAvailable else { return }
    let status = try? await store.statusForAuthorizationRequest(toShare: Self.shareTypes, read: Self.readTypes)
    needsAsking = status == .shouldRequest
  }

  /// Saves the Watch's new workouts and readings and follows deletions.
  /// Apple Health can't be read while the phone is locked; a pass that
  /// fails keeps its place and runs again next time.
  public func importWatch() async {
    guard asked, Self.isAvailable, !importing else { return }
    importing = true
    defer { importing = false }
    do {
      if let latest = try await Self.importWatch(store: store, database: database) {
        watch = try database.watchLatest() ?? latest
      }
      watchProblem = nil
    } catch let error as HKError where error.code == .errorDatabaseInaccessible {
      // Locked: the same.
    } catch {
      watchProblem = "Watch data not saved yet: \(error.localizedDescription)"
    }
  }

  /// Sends what changed. Calls while one runs make it run once more.
  public func writeChanges() async {
    guard asked, Self.isAvailable else { return }
    guard !writing else {
      again = true
      return
    }
    writing = true
    defer { writing = false }
    repeat {
      again = false
      do {
        if let at = try await Self.send(store: store, database: database) { lastWritten = at }
        problem = nil
      } catch {
        // Kept for the next pass: the ledger only holds what was written.
        problem = "Not written to Apple Health yet: \(error.localizedDescription)"
      }
    } while again
  }

  // MARK: - HealthKit

  static var shareTypes: Set<HKSampleType> {
    Set(AppleHealthMap.allTypes.map { HKQuantityType(HKQuantityTypeIdentifier(rawValue: $0)) })
  }

  /// Writes in batches of 100 records (the first connect sends the whole
  /// past), then deletions. Each batch is in the ledger as soon as Apple
  /// Health has it, so a pass cut short (the phone locked) goes on later.
  /// Returns when it wrote, nil when nothing had changed.
  nonisolated static func send(store: HKHealthStore, database: LocalDatabase) async throws -> Date? {
    let changes = try await Task.detached(priority: .utility) { try database.appleHealthChanges() }.value
    if changes.isEmpty { return nil }
    var writes: [(record: AppleHealthRecord, version: Int64, remove: [String: String])] = []
    var deletes: [(key: String, written: [String: String])] = []
    for change in changes {
      switch change {
      case .write(let record, let version, let remove): writes.append((record, version, remove))
      case .delete(let key, let written): deletes.append((key, written))
      }
    }
    for start in stride(from: 0, to: writes.count, by: 100) {
      let batch = writes[start..<min(start + 100, writes.count)]
      try await store.save(batch.flatMap { objects($0.record, version: $0.version) })
      try await delete(batch.reduce(into: [:]) { $0.merge($1.remove) { a, _ in a } }, store: store)
      try database.appleHealthWritten(batch.map { ($0.record, $0.version) })
      try database.setAppleHealthWritten(at: Date())
    }
    if !deletes.isEmpty {
      try await delete(deletes.reduce(into: [:]) { $0.merge($1.written) { a, _ in a } }, store: store)
      try database.appleHealthDeleted(keys: deletes.map(\.key))
      try database.setAppleHealthWritten(at: Date())
    }
    return try database.appleHealthWrittenAt()
  }

  /// A record's samples (blood pressure's two in one correlation), each
  /// with its sync identifier and version, so Apple Health replaces an
  /// older copy instead of adding one.
  nonisolated static func objects(_ record: AppleHealthRecord, version: Int64) -> [HKObject] {
    func metadata(_ syncId: String) -> [String: Any] {
      var m: [String: Any] = [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: NSNumber(value: version)]
      if let name = record.foodName { m[HKMetadataKeyFoodType] = name }
      return m
    }
    let samples = record.samples.map { s in
      HKQuantitySample(
        type: HKQuantityType(HKQuantityTypeIdentifier(rawValue: s.type)),
        quantity: HKQuantity(unit: HKUnit(from: s.unit), doubleValue: s.value), start: record.at, end: record.at,
        metadata: metadata(s.syncId))
    }
    guard let correlationId = record.correlationSyncId else { return samples }
    let pair = samples.filter { $0.quantityType.identifier == AppleHealthMap.systolic || $0.quantityType.identifier == AppleHealthMap.diastolic }
    let rest = samples.filter { !pair.contains($0) }
    let correlation = HKCorrelation(
      type: HKCorrelationType(.bloodPressure), start: record.at, end: record.at, objects: Set(pair),
      metadata: metadata(correlationId))
    return [correlation] + rest
  }

  /// Deletes Specimen's samples by sync identifier, per type. A blood pressure
  /// correlation goes first, then its samples (docs/assumed.md).
  nonisolated static func delete(_ written: [String: String], store: HKHealthStore) async throws {
    let byType = Dictionary(grouping: written, by: \.value).mapValues { $0.map(\.key) }
    for (type, ids) in byType.sorted(by: { ($0.key.hasPrefix("HKCorrelation") ? 0 : 1, $0.key) < ($1.key.hasPrefix("HKCorrelation") ? 0 : 1, $1.key) }) {
      let objectType: HKObjectType =
        type == AppleHealthMap.bloodPressureCorrelation
        ? HKCorrelationType(.bloodPressure) : HKQuantityType(HKQuantityTypeIdentifier(rawValue: type))
      let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: ids)
      do {
        _ = try await store.deleteObjects(of: objectType, predicate: predicate)
      } catch let error as HKError where error.code == .errorNoData {
        // Already gone (deleted in the Health app): nothing to do.
      }
    }
  }
}
