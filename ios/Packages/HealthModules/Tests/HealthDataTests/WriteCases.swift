import Foundation
import GRDB
import Testing

@testable import HealthCore
@testable import HealthData

/// The save cases of step 1 of docs/local-first-plan.md, one or more per
/// save kind, each with its seed (the rows it starts from) and its save.
/// Step 1 ran them against local Supabase (the phone saves what the server
/// saves); since the switch (step 3) PhoneWritesTests runs them on the
/// phone against the rows step 1 left.

/// A row by table and primary key (the key's values as JSON text).
struct RowRef: Hashable, Sendable {
  let table: String
  let key: String

  init(table: String, key: [DatabaseValue]) {
    self.table = table
    self.key = RowCodec.encode(key)
  }
}

/// The save kinds as the outbox named them, labels for the cases only.
enum OutboxKind: String, Sendable, CaseIterable {
  case addWeight, deleteWeight, updateWeight, addBloodPressure, updateBloodPressure, deleteBloodPressure
  case saveSessionSets, setSessionExercises, changeTemplateExercise, createExercise, updateExerciseSettings, startSession
  case deleteSession, updateTemplateExercise, updateExerciseIncrement, updateExerciseMuscles, moveTemplateExercise
  case removeTemplateExercise, createTemplate, renameTemplate, deleteTemplate, setSessionTemplate, setTemplateArchived
  case setTemplatePosition, updateExercise, deleteExercise, logEntry, deleteEntry, setFoodDayMark, updateEntry, setEatenAt
  case createFood, updateFood, setFoodArchived, saveMeal, setMealArchived, saveTargets, recordSuggestion, keepGoalSnapshot
  case logIntake, deleteIntake, setLogTime, startNight, endNight, resumeNight, deleteNight, confirmNight
  case saveIntakeProduct, saveSubstanceFood, settleNight, setSubstanceArchived, deleteSubstance, setSupplementSwitches
  case setRoutineItems, setRoutineSchedule, skipRoutine, unskipRoutine, saveProfile, saveRestAfterLastSet
  case saveMicrosMarker, saveSubstanceSwitches, saveAlcoholOnSubstances, saveTodayLists, saveAccentColor
  case saveSupplementDaily, saveShowRir, saveShowPhotos, saveShowBloodPressure, saveCaffeineFreeLevel
  case saveCaffeineHalfLife, keepCaffeineHalfLife, postponePhotoDay, deletePhoto, savePhotoSettings, savePhoto
  case removePhotoFiles
}

@Suite struct WriteCaseTests {
  @Test func everyKindHasACase() {
    let covered = Set(matchCases.flatMap(\.kinds))
    for kind in OutboxKind.allCases { #expect(covered.contains(kind), "no case for \(kind.rawValue)") }
  }
}

// MARK: - Rows and their comparison

enum Rows {
  typealias Snapshot = [RowRef: [String: DatabaseValue]]

  /// Every mirror row, by table and key.
  static func of(_ phone: LocalDatabase) throws -> Snapshot {
    try phone.writer.read { db in
      var out: Snapshot = [:]
      for t in MirrorSchema.tables {
        for row in try Row.fetchAll(db, sql: "SELECT * FROM \(t.name.quotedDatabaseIdentifier)") {
          var values: [String: DatabaseValue] = [:]
          for c in t.columns { values[c.name] = row[c.name] }
          out[RowRef(table: t.name, key: t.primaryKey.map { values[$0] ?? .null })] = values
        }
      }
      return out
    }
  }

  /// The sync stamps: the server's own on every row.
  static let stamps: Set<String> = ["updated_at", "change_xid"]
  /// Set to the moment of the save: the phone's clock and the server's
  /// transaction differ by the request's time.
  static let moments: Set<String> = ["created_at", "deleted_at", "changed_at"]

  /// Every row the save changed on either side must be the same on both,
  /// and held by the save (`held`, when it went through the outbox). A new
  /// row the server gave its own id (addWeight's upsert on the time) is
  /// matched to the phone's by its other columns.
  static func compare(_ name: String, before: Snapshot, onPhone: Snapshot, onServer: Snapshot, held: Set<RowRef>?) throws {
    let touched = changed(before, onPhone).union(changed(before, onServer))
    #expect(!touched.isEmpty, "\(name): nothing changed")
    var onlyPhone = touched.filter { onServer[$0] == nil && onPhone[$0] != nil }
    var onlyServer = touched.filter { onPhone[$0] == nil && onServer[$0] != nil }
    for p in onlyPhone {
      let key = Set(MirrorSchema.table(p.table)!.primaryKey)
      let strip = { (row: [String: DatabaseValue]) in row.filter { !key.contains($0.key) } }
      if let s = onlyServer.first(where: { $0.table == p.table && difference(strip(onPhone[p]!), strip(onServer[$0]!), table: p.table) == nil }) {
        onlyPhone.remove(p)
        onlyServer.remove(s)
      }
    }
    for ref in touched.sorted(by: { ($0.table, $0.key) < ($1.table, $1.key) }) {
      let pairedPhone = onServer[ref] == nil && onPhone[ref] != nil && !onlyPhone.contains(ref)
      let pairedServer = onPhone[ref] == nil && onServer[ref] != nil && !onlyServer.contains(ref)
      if !pairedPhone, !pairedServer, let diff = difference(onPhone[ref], onServer[ref], table: ref.table) {
        Issue.record("\(name): \(ref.table) \(ref.key): \(diff)")
      }
      if let held, !pairedServer { #expect(held.contains(ref), "\(name): \(ref.table) \(ref.key) changed but isn't held") }
    }
  }

  static func changed(_ a: Snapshot, _ b: Snapshot) -> Set<RowRef> {
    Set(Set(a.keys).union(b.keys).filter { difference(a[$0], b[$0], table: $0.table) != nil })
  }

  /// nil when the two rows are the same, else what differs.
  static func difference(_ phone: [String: DatabaseValue]?, _ server: [String: DatabaseValue]?, table: String) -> String? {
    switch (phone, server) {
    case (nil, nil): return nil
    case (nil, _): return "not on the phone"
    case (_, nil): return "not on the server"
    case (let p?, let s?):
      let columns = MirrorSchema.table(table)!.columns.filter { !stamps.contains($0.name) && (p[$0.name] != nil || s[$0.name] != nil) }
      let diffs = columns.compactMap { c -> String? in
        let (a, b) = (p[c.name] ?? .null, s[c.name] ?? .null)
        return same(c, a, b) ? nil : "\(c.name) phone \(a) server \(b)"
      }
      return diffs.isEmpty ? nil : diffs.joined(separator: "; ")
    }
  }

  /// A history row's copy of its row: the stamps left out, times as instants
  /// (Postgres writes +00:00 where the phone writes Z).
  static func sameJSON(_ a: Any, _ b: Any) -> Bool {
    switch (a, b) {
    case (let x as [String: Any], let y as [String: Any]):
      let keys = Set(x.keys).union(y.keys).subtracting(stamps)
      return keys.allSatisfy { sameJSON(x[$0] ?? NSNull(), y[$0] ?? NSNull()) }
    case (let x as [Any], let y as [Any]):
      return x.count == y.count && zip(x, y).allSatisfy { sameJSON($0, $1) }
    case (let x as String, let y as String):
      if x == y { return true }
      guard x.contains("T"), let dx = Timestamp.parse(x), let dy = Timestamp.parse(y) else { return false }
      return dx == dy
    default:
      return (a as AnyObject).isEqual(b)
    }
  }

  static func same(_ c: MirrorColumn, _ a: DatabaseValue, _ b: DatabaseValue) -> Bool {
    if a.isNull || b.isNull { return a.isNull && b.isNull }
    switch c.kind {
    case .integer, .boolean, .real:
      return Double.fromDatabaseValue(a) == Double.fromDatabaseValue(b)
    case .json:
      guard let x = String.fromDatabaseValue(a), let y = String.fromDatabaseValue(b),
        let jx = try? JSONSerialization.jsonObject(with: Data(x.utf8), options: .fragmentsAllowed),
        let jy = try? JSONSerialization.jsonObject(with: Data(y.utf8), options: .fragmentsAllowed)
      else { return a == b }
      return sameJSON(jx, jy)
    case .text:
      guard let x = String.fromDatabaseValue(a), let y = String.fromDatabaseValue(b) else { return a == b }
      if c.pgType.hasPrefix("timestamp"), let dx = Timestamp.parse(x), let dy = Timestamp.parse(y) {
        return moments.contains(c.name) ? abs(dx.timeIntervalSince(dy)) < 120 : dx == dy
      }
      return x == y
    }
  }
}

// MARK: - The cases

typealias Ids = [String: String]

struct MatchCase: Sendable {
  let name: String
  let kinds: [OutboxKind]
  var seed: @Sendable (LocalDatabase, inout Ids) throws -> Void = { _, _ in }
  let save: @Sendable (LocalDatabase, Ids) throws -> Void

  init(
    _ name: String, _ kinds: [OutboxKind], seed: @escaping @Sendable (LocalDatabase, inout Ids) throws -> Void = { _, _ in },
    save: @escaping @Sendable (LocalDatabase, Ids) throws -> Void
  ) {
    self.name = name
    self.kinds = kinds
    self.seed = seed
    self.save = save
  }
}

private var now: Date { Date() }
private let today = FoodDay.foodDayKey(now)
private let photoDay = "2026-11-22"
private func ago(_ hours: Double) -> String { Stored.iso(now.addingTimeInterval(-hours * 3600)) }
private func uuid() -> String { UUID().uuidString.lowercased() }

private let oatsLabel = FoodLabel(
  name: "Oats", per100: Per100(kcal: 370.5, protein: 13, carbs: 60, fat: 7, fiber: 10), defaultGrams: 40,
  micros: [Micro(key: "iron", name: "Iron", unit: "mg", amount: 4.25)])
private let milkLabel = FoodLabel(name: "Milk", unit: "ml", per100: Per100(kcal: 46, protein: 3.4, carbs: 4.8, fat: 1.5, fiber: nil))
private let fishOil = FoodLabel(
  name: "Fish oil", per100: Per100(kcal: 900, protein: 0, carbs: 0, fat: 100, fiber: nil), micros: [], substance: "supplement",
  serving: 1.25)

private func exercise(_ name: String, _ muscle: String = "Chest", secondary: [String]? = ["Triceps"]) -> NewExercise {
  NewExercise(name: name, muscleGroup: muscle, secondaryMuscles: secondary, equipment: "Dumbbell", incrementKg: 2.5)
}

/// A template "Push" with three exercises, and a workout following it
/// (no list of its own) and one with its own list.
private func gym(_ p: LocalDatabase, _ ids: inout Ids) throws {
  for (key, name) in [("e1", "Press"), ("e2", "Fly"), ("e3", "Dip")] {
    let e = exercise(name)
    try p.createExercise(e, now: now)
    ids[key] = e.id
  }
  ids["t"] = try p.createTemplate(name: "Push", now: now)
  for key in ["e1", "e2", "e3"] {
    ids["r\(key.dropFirst())"] = try p.changeTemplateExercise(templateId: ids["t"]!, from: nil, to: ids[key]!, now: now)
  }
  ids["s"] = try p.startSession(templateId: ids["t"]!, now: now.addingTimeInterval(-7200))
  ids["own"] = try p.startSession(templateId: ids["t"]!, now: now.addingTimeInterval(-3600))
  try p.setSessionExercises(sessionId: ids["own"]!, exerciseIds: [ids["e2"]!], now: now)
}

private func sets(_ ids: Ids, done: Bool) -> [SetInput] {
  [
    SetInput(id: uuid(), exercise_id: ids["e1"]!, position: 0, reps: 8, weight_kg: 62.5, is_warmup: false, rir: 2, done_at: done ? ago(1.5) : nil),
    SetInput(id: uuid(), exercise_id: ids["e1"]!, position: 1, reps: 5, weight_kg: 40, is_warmup: true, rir: nil, done_at: done ? ago(1.4) : nil),
    SetInput(id: uuid(), exercise_id: ids["e2"]!, position: 2, reps: 12, weight_kg: 14, is_warmup: false, rir: 0, done_at: done ? ago(1.2) : nil),
  ]
}

private func foods(_ p: LocalDatabase, _ ids: inout Ids) throws {
  ids["oats"] = try p.createFood(oatsLabel, now: now)
  ids["milk"] = try p.createFood(milkLabel, now: now)
}

/// Oats and milk logged today, and saved as a meal.
private func meal(_ p: LocalDatabase, _ ids: inout Ids) throws {
  try foods(p, &ids)
  ids["meal"] = uuid()
  try p.saveMeal(
    id: ids["meal"]!, name: "Porridge", items: [MealItemInput(foodId: ids["oats"]!, grams: 60), MealItemInput(foodId: ids["milk"]!, grams: 200)],
    now: now)
  ids["entry"] = try p.logEntry(
    day: today, name: "Porridge", mealId: ids["meal"]!,
    items: [MealItemInput(foodId: ids["oats"]!, grams: 60), MealItemInput(foodId: ids["milk"]!, grams: 200)], now: now)
}

private func product(_ substance: String, _ name: String, unit: String, dose: Double, strength: Double?, strengthUnit: String?)
  -> IntakeProductInput
{
  IntakeProductInput(substance: substance, name: name, unit: unit, defaultDose: dose, strength: strength, strengthUnit: strengthUnit)
}

/// Vitamin D (a product) and fish oil (a food) on the AM list, vitamin D
/// logged an hour ago.
private func supplements(_ p: LocalDatabase, _ ids: inout Ids) throws {
  let d = product("supplement", "Vitamin D", unit: "dose", dose: 1, strength: 25, strengthUnit: "µg")
  try p.saveIntakeProduct(d, now: now)
  ids["d"] = d.id
  ids["oil"] = try p.createFood(fishOil, now: now)
  try p.setRoutineItems(
    routine: "am",
    items: [
      RoutineItem(id: uuid(), routine: "am", position: 0, ref: ItemRef(productId: d.id, foodId: nil)),
      RoutineItem(id: uuid(), routine: "am", position: 1, ref: ItemRef(productId: nil, foodId: ids["oil"]!)),
    ], now: now)
  let made = try p.writer.read { try Readouts.intakeProducts($0) }.first { $0.id == d.id }!
  ids["dlog"] = try p.logIntake(product: made, at: ago(1), routine: "am", now: now)
}

/// A night out from 30 hours ago, ended now, with food logged after its
/// day's 04:00 (one hour and three hours after it), moved to its day.
private func night(_ p: LocalDatabase, _ ids: inout Ids, end: Bool = true) throws {
  try foods(p, &ids)
  ids["night"] = try p.startNight(at: now.addingTimeInterval(-30 * 3600), now: now)
  let day = FoodDay.foodDayKey(now.addingTimeInterval(-30 * 3600))
  let boundary = NightsOut.boundary(day)
  ids["day"] = day
  ids["boundary"] = String(boundary)
  for (key, hours) in [("f1", 1.0), ("f3", 3.0)] {
    ids[key] = try p.logEntry(
      day: FoodDay.addDays(day, 1), name: "Toast", mealId: nil, items: [MealItemInput(foodId: ids["oats"]!, grams: 50)],
      exactAt: isoString(ms: boundary + hours * 3_600_000), now: now)
  }
  if end { try p.endNight(id: ids["night"]!, now: now) }
}

private func photo(_ p: LocalDatabase, _ ids: inout Ids) throws {
  let taken = now.addingTimeInterval(-600)
  let paths = p.newPhotoPaths(pose: "front", takenAt: taken)
  let files = try PhotoFiles(remote: nil, userId: p.userId)
  try files.store(Data("photo".utf8), path: paths.path)
  try files.store(Data("thumb".utf8), path: paths.thumbPath)
  ids["photo"] = try p.savePhoto(pose: "front", takenAt: taken, path: paths.path, thumbPath: paths.thumbPath, width: 1200, height: 1600, now: now)
}

/// The one weigh-in, by the id the server gave it.
private func weighIn(_ p: LocalDatabase) throws -> String {
  try p.writer.read { try String.fetchOne($0, sql: "SELECT id FROM body_weights")! }
}

private func goal(_ day: String, total: Double) -> GoalSnapshot {
  GoalSnapshot(
    day: day, kind: "maintenance", total_kcal: total, baseline_kcal: 2000.4, resting_kcal: 1700, resting_from: "formula",
    digestion_kcal: 170.5, adjustment_kcal: -20, activity_kcal: 600, activity_source: "oura", deficit_kcal: 300, protein_g: 150)
}

let matchCases: [MatchCase] = weightCases + trainCases + foodCases + substanceCases + supplementCases + settingsCases + photoCases

private let weightCases: [MatchCase] = [
  MatchCase("addWeight", [.addWeight]) { p, _ in _ = try p.addWeight(kg: 80.4, measuredAt: ago(1), now: now) },
  MatchCase("addWeight at a taken time", [.addWeight], seed: { p, ids in ids["at"] = ago(2); try p.addWeight(kg: 81, measuredAt: ids["at"]!, now: now) }) {
    p, ids in _ = try p.addWeight(kg: 80.7, measuredAt: ids["at"]!, now: now)
  },
  MatchCase("updateWeight", [.updateWeight], seed: { p, ids in ids["w"] = try p.addWeight(kg: 81, measuredAt: ago(2), now: now) }) {
    p, _ in try p.updateWeight(id: try weighIn(p), kg: 79.95, measuredAt: ago(3), now: now)
  },
  MatchCase("deleteWeight", [.deleteWeight], seed: { p, ids in ids["w"] = try p.addWeight(kg: 81, measuredAt: ago(2), now: now) }) {
    p, _ in try p.deleteWeight(id: try weighIn(p), now: now)
  },
  MatchCase("addBloodPressure", [.addBloodPressure]) { p, _ in
    _ = try p.addBloodPressure(systolic: 128, diastolic: 82, pulse: 61, note: "fasted", measuredAt: ago(1), now: now)
  },
  MatchCase(
    "updateBloodPressure", [.updateBloodPressure],
    seed: { p, ids in ids["b"] = try p.addBloodPressure(systolic: 128, diastolic: 82, pulse: 61, note: nil, measuredAt: ago(2), now: now) }
  ) { p, ids in
    try p.updateBloodPressure(id: ids["b"]!, systolic: 126, diastolic: 80, pulse: nil, note: "after coffee", measuredAt: ago(3), now: now)
  },
  MatchCase(
    "deleteBloodPressure", [.deleteBloodPressure],
    seed: { p, ids in ids["b"] = try p.addBloodPressure(systolic: 128, diastolic: 82, pulse: 61, note: nil, measuredAt: ago(2), now: now) }
  ) { p, ids in try p.deleteBloodPressure(id: ids["b"]!, now: now) },
]

private let trainCases: [MatchCase] = [
  MatchCase("createExercise", [.createExercise]) { p, _ in try p.createExercise(exercise("Cable fly", secondary: ["Triceps", "Chest", "Triceps"]), now: now) },
  MatchCase("createExercise, guessed muscles", [.createExercise]) { p, _ in
    try p.createExercise(exercise("Bench press", secondary: nil), now: now)
  },
  MatchCase("createTemplate", [.createTemplate]) { p, _ in _ = try p.createTemplate(name: " Full Body A ", now: now) },
  MatchCase("changeTemplateExercise, added", [.changeTemplateExercise], seed: gym) { p, ids in
    let e = exercise("Row", "Back")
    try p.createExercise(e, now: now)
    _ = try p.changeTemplateExercise(templateId: ids["t"]!, from: nil, to: e.id, now: now)
  },
  MatchCase("changeTemplateExercise, swapped", [.changeTemplateExercise], seed: { p, ids in
    try gym(p, &ids)
    let e = exercise("Row", "Back")
    try p.createExercise(e, now: now)
    ids["e4"] = e.id
  }) { p, ids in _ = try p.changeTemplateExercise(templateId: ids["t"]!, from: ids["e1"]!, to: ids["e4"]!, now: now) },
  MatchCase("changeTemplateExercise, to one it has", [.changeTemplateExercise], seed: gym) { p, ids in
    _ = try p.changeTemplateExercise(templateId: ids["t"]!, from: ids["e1"]!, to: ids["e2"]!, now: now)
  },
  MatchCase("changeTemplateExercise, removed", [.changeTemplateExercise], seed: gym) { p, ids in
    _ = try p.changeTemplateExercise(templateId: ids["t"]!, from: ids["e3"]!, to: nil, now: now)
  },
  MatchCase("startSession", [.startSession], seed: gym) { p, ids in _ = try p.startSession(templateId: ids["t"]!, now: now) },
  MatchCase("startSession, no template", [.startSession]) { p, _ in _ = try p.startSession(templateId: nil, now: now) },
  MatchCase("saveSessionSets", [.saveSessionSets], seed: gym) { p, ids in
    try p.saveSessionSets(sessionId: ids["s"]!, sets: sets(ids, done: true), finishedAt: ago(1), now: now)
  },
  MatchCase("saveSessionSets, replaced, no finish", [.saveSessionSets], seed: { p, ids in
    try gym(p, &ids)
    try p.saveSessionSets(sessionId: ids["s"]!, sets: sets(ids, done: true), now: now)
  }) { p, ids in
    var kept = try p.writer.read { db in
      try Row.fetchAll(db, sql: "SELECT * FROM sets WHERE session_id = ? ORDER BY position", arguments: [ids["s"]!]).map {
        SetInput(
          id: $0["id"], exercise_id: $0["exercise_id"], position: $0["position"], reps: $0["reps"], weight_kg: $0["weight_kg"],
          is_warmup: $0["is_warmup"], rir: $0["rir"], done_at: $0["done_at"])
      }
    }
    kept.removeLast()
    kept.append(SetInput(id: uuid(), exercise_id: ids["e3"]!, position: 2, reps: 10, weight_kg: 0, is_warmup: false, rir: 1, done_at: ago(0.5)))
    try p.saveSessionSets(sessionId: ids["s"]!, sets: kept, now: now)
  },
  MatchCase("setSessionExercises", [.setSessionExercises], seed: gym) { p, ids in
    try p.setSessionExercises(sessionId: ids["s"]!, exerciseIds: [ids["e3"]!, ids["e1"]!], now: now)
  },
  MatchCase("updateExerciseSettings", [.updateExerciseSettings], seed: gym) { p, ids in
    try p.updateExerciseSettings(exerciseId: ids["e1"]!, patch: ExerciseSettingsPatch(restSeconds: 93, note: "  slow  "), now: now)
  },
  MatchCase("updateExerciseSettings, note cleared", [.updateExerciseSettings], seed: { p, ids in
    try gym(p, &ids)
    try p.updateExerciseSettings(exerciseId: ids["e1"]!, patch: ExerciseSettingsPatch(note: "slow"), now: now)
  }) { p, ids in try p.updateExerciseSettings(exerciseId: ids["e1"]!, patch: ExerciseSettingsPatch(note: .some(nil)), now: now) },
  MatchCase("deleteSession", [.deleteSession], seed: { p, ids in
    try gym(p, &ids)
    try p.saveSessionSets(sessionId: ids["s"]!, sets: sets(ids, done: true), now: now)
  }) { p, ids in try p.deleteSession(id: ids["s"]!, now: now) },
  MatchCase("updateTemplateExercise", [.updateTemplateExercise], seed: gym) { p, ids in
    try p.updateTemplateExercise(id: ids["r1"]!, numbers: TemplateNumbers(targetSets: 4, repLow: 6, repHigh: 10), now: now)
  },
  MatchCase("updateExerciseIncrement", [.updateExerciseIncrement], seed: gym) { p, ids in
    try p.updateExerciseIncrement(exerciseId: ids["e1"]!, kg: 1.25, now: now)
  },
  MatchCase("updateExerciseMuscles", [.updateExerciseMuscles], seed: gym) { p, ids in
    try p.updateExerciseMuscles(
      exerciseId: ids["e1"]!, primary: "Side delts", secondary: ["Triceps", "Side delts", "Nope"], shares: ["Triceps": 0.75],
      now: now)
  },
  MatchCase("moveTemplateExercise up", [.moveTemplateExercise], seed: gym) { p, ids in try p.moveTemplateExercise(id: ids["r2"]!, up: true, now: now) },
  MatchCase("moveTemplateExercise down", [.moveTemplateExercise], seed: gym) { p, ids in
    try p.moveTemplateExercise(id: ids["r2"]!, up: false, now: now)
  },
  MatchCase("removeTemplateExercise", [.removeTemplateExercise], seed: gym) { p, ids in try p.removeTemplateExercise(id: ids["r1"]!, now: now) },
  MatchCase("renameTemplate", [.renameTemplate], seed: gym) { p, ids in try p.renameTemplate(id: ids["t"]!, name: "Push B", now: now) },
  MatchCase("deleteTemplate", [.deleteTemplate], seed: gym) { p, ids in try p.deleteTemplate(id: ids["t"]!, now: now) },
  MatchCase("setSessionTemplate", [.setSessionTemplate], seed: { p, ids in
    try gym(p, &ids)
    ids["t2"] = try p.createTemplate(name: "Pull", now: now)
  }) { p, ids in try p.setSessionTemplate(sessionId: ids["s"]!, templateId: ids["t2"]!, now: now) },
  MatchCase("setSessionTemplate, none", [.setSessionTemplate], seed: gym) { p, ids in
    try p.setSessionTemplate(sessionId: ids["s"]!, templateId: nil, now: now)
  },
  MatchCase("setTemplateArchived", [.setTemplateArchived], seed: gym) { p, ids in try p.setTemplateArchived(id: ids["t"]!, archived: true, now: now) },
  MatchCase("setTemplateArchived, restored", [.setTemplateArchived], seed: { p, ids in
    try gym(p, &ids)
    try p.setTemplateArchived(id: ids["t"]!, archived: true, now: now)
  }) { p, ids in try p.setTemplateArchived(id: ids["t"]!, archived: false, now: now) },
  MatchCase("setTemplatePosition", [.setTemplatePosition], seed: gym) { p, ids in
    try p.setTemplateOrder(templateId: ids["t"]!, exerciseIds: [ids["e3"]!, ids["e1"]!], now: now)
  },
  MatchCase("updateExercise", [.updateExercise], seed: gym) { p, ids in
    try p.updateExercise(id: ids["e1"]!, name: "Bicep Curl (EZ Bar)", equipment: "EZ bar", now: now)
  },
  MatchCase("deleteExercise", [.deleteExercise], seed: gym) { p, ids in try p.deleteExercise(id: ids["e2"]!, now: now) },
]

private let foodCases: [MatchCase] = [
  MatchCase("createFood", [.createFood]) { p, _ in
    var label = oatsLabel
    label.brand = "Elovena"
    label.barcode = "6410405082657"
    label.catalog_source = "openfoodfacts"
    _ = try p.createFood(label, now: now)
  },
  MatchCase("createFood, a supplement", [.createFood], seed: supplements) { p, _ in
    _ = try p.createFood(FoodLabel(name: "Protein bar", per100: Per100(kcal: 350, protein: 30, carbs: 30, fat: 10, fiber: 5), substance: "supplement", serving: 60), now: now)
  },
  MatchCase("updateFood", [.updateFood], seed: meal) { p, ids in
    var label = oatsLabel
    label.name = "Rolled oats"
    label.kcal_100g = 372
    try p.updateFood(id: ids["oats"]!, label: label, now: now)
  },
  MatchCase("updateFood, only new logs", [.updateFood], seed: meal) { p, ids in
    var label = oatsLabel
    label.kcal_100g = 380
    try p.updateFood(id: ids["oats"]!, label: label, fixPast: false, now: now)
  },
  MatchCase("updateFood, made a supplement", [.updateFood], seed: meal) { p, ids in
    var label = milkLabel
    label.substance = "supplement"
    label.unit = "g"
    label.serving = 5
    try p.updateFood(id: ids["milk"]!, label: label, now: now)
  },
  MatchCase("updateFood, no longer a supplement", [.updateFood], seed: supplements) { p, ids in
    var label = fishOil
    label.substance = nil
    label.serving = nil
    try p.updateFood(id: ids["oil"]!, label: label, now: now)
  },
  MatchCase("logEntry", [.logEntry], seed: foods) { p, ids in
    _ = try p.logEntry(
      day: today, name: "Oats and milk", mealId: nil,
      items: [MealItemInput(foodId: ids["oats"]!, grams: 55.5), MealItemInput(foodId: ids["milk"]!, grams: 150)], now: now)
  },
  MatchCase("logEntry, saved as a meal", [.logEntry, .saveMeal], seed: foods) { p, ids in
    _ = try p.logEntry(
      day: today, name: "Porridge", mealId: nil, items: [MealItemInput(foodId: ids["oats"]!, grams: 60)], saveAsMeal: true, now: now)
  },
  MatchCase("logEntry, a supplement at its time", [.logEntry], seed: supplements) { p, ids in
    _ = try p.logEntry(
      day: today, name: "Fish oil", mealId: nil, items: [MealItemInput(foodId: ids["oil"]!, grams: 2.5)], routine: "am", exactAt: ago(0.5),
      now: now)
  },
  MatchCase("updateEntry", [.updateEntry], seed: meal) { p, ids in
    let kept = try p.writer.read { db in
      try String.fetchOne(db, sql: "SELECT id FROM food_entry_items WHERE entry_id = ? AND food_id = ?", arguments: [ids["entry"]!, ids["oats"]!])!
    }
    try p.updateEntry(
      id: ids["entry"]!, name: "Big porridge", items: [MealItemInput(id: kept, foodId: ids["oats"]!, grams: 90), MealItemInput(foodId: ids["milk"]!, grams: 250)],
      now: now)
  },
  MatchCase("deleteEntry", [.deleteEntry], seed: meal) { p, ids in try p.deleteEntry(id: ids["entry"]!, now: now) },
  MatchCase("setEatenAt", [.setEatenAt], seed: meal) { p, ids in
    let day = try p.writer.read { try String.fetchOne($0, sql: "SELECT day FROM food_entries WHERE id = ?", arguments: [ids["entry"]!])! }
    // The food day's first minute (04:00), always before the entry was logged
    // (the real clock): 08:30 came after it on mornings, so the recorded order
    // of the times flipped and the case failed from 04:00 to 08:30.
    try p.setEatenAt(id: ids["entry"]!, eatenAt: isoString(ms: FoodDay.zonedToUtcMs(day, 4, 0)), now: now)
  },
  MatchCase("setEatenAt, cleared", [.setEatenAt], seed: meal) { p, ids in try p.setEatenAt(id: ids["entry"]!, eatenAt: nil, now: now) },
  MatchCase("setFoodArchived", [.setFoodArchived], seed: meal) { p, ids in try p.setFoodArchived(id: ids["oats"]!, archived: true, now: now) },
  MatchCase("setFoodArchived, restored", [.setFoodArchived], seed: { p, ids in
    try meal(p, &ids)
    try p.setFoodArchived(id: ids["oats"]!, archived: true, now: now)
  }) { p, ids in try p.setFoodArchived(id: ids["oats"]!, archived: false, now: now) },
  MatchCase("setMealArchived", [.setMealArchived], seed: meal) { p, ids in try p.setMealArchived(id: ids["meal"]!, archived: true, now: now) },
  MatchCase("saveMeal, replaced", [.saveMeal], seed: meal) { p, ids in
    try p.saveMeal(id: ids["meal"]!, name: "Oats only", items: [MealItemInput(foodId: ids["oats"]!, grams: 80)], now: now)
  },
  MatchCase("saveTargets", [.saveTargets]) { p, _ in try p.saveTargets(TargetsInput(dailyKcal: 2000, dailyProteinG: 150, deficitKcal: 300), now: now) },
  MatchCase("saveTargets, changed", [.saveTargets], seed: { p, _ in
    try p.saveTargets(TargetsInput(dailyKcal: 2000, dailyProteinG: 150, deficitKcal: 300), now: now)
  }) { p, _ in try p.saveTargets(TargetsInput(dailyKcal: nil, dailyProteinG: nil, deficitKcal: -250), now: now) },
  MatchCase("setFoodDayMark", [.setFoodDayMark]) { p, _ in try p.setFoodDayMark(day: FoodDay.addDays(today, -1), status: .fasted, now: now) },
  MatchCase("setFoodDayMark, cleared", [.setFoodDayMark], seed: { p, _ in
    try p.setFoodDayMark(day: FoodDay.addDays(today, -1), status: .notLogged, now: now)
  }) { p, _ in try p.setFoodDayMark(day: FoodDay.addDays(today, -1), status: nil, now: now) },
  MatchCase("recordSuggestion", [.recordSuggestion], seed: meal) { p, ids in
    try p.recordSuggestion(
      SuggestionRecord(
        day: today, accepted: true, mealId: ids["meal"]!, entryId: ids["entry"]!, name: "Porridge",
        items: [.init(foodId: ids["oats"]!, grams: 50)], kcal: 312.46, protein: 20.04, kcalLeft: 200, proteinLeft: nil,
        estimate: .init(through: ago(1), activeSoFar: 123.4, bedtimeMin: 600.4, raw: 12.5, correction: -1.2, goalByBedtime: 2100.7)),
      now: now)
  },
  MatchCase("recordSuggestion, declined", [.recordSuggestion], seed: meal) { p, ids in
    try p.recordSuggestion(
      SuggestionRecord(
        day: today, accepted: false, mealId: ids["meal"]!, entryId: nil, name: "Porridge", items: [], kcal: 300, protein: 20,
        kcalLeft: nil, proteinLeft: nil, estimate: nil), now: now)
  },
  MatchCase("keepGoalSnapshot", [.keepGoalSnapshot]) { p, _ in _ = try p.keepGoalSnapshot(goal(today, total: 2400.6), now: now) },
  MatchCase("keepGoalSnapshot, changed", [.keepGoalSnapshot], seed: { p, _ in _ = try p.keepGoalSnapshot(goal(today, total: 2400.6), now: now) }) {
    p, _ in
    var g = goal(today, total: 2210.4)
    g.resting_kcal = nil
    g.resting_from = nil
    g.protein_g = nil
    _ = try p.keepGoalSnapshot(g, now: now)
  },
]

private let substanceCases: [MatchCase] = [
  MatchCase("saveIntakeProduct, supplement", [.saveIntakeProduct]) { p, _ in
    try p.saveIntakeProduct(product("supplement", "Magnesium", unit: "dose", dose: 2, strength: 150, strengthUnit: "mg"), now: now)
  },
  MatchCase("saveIntakeProduct, caffeine", [.saveIntakeProduct]) { p, _ in
    try p.saveIntakeProduct(product("caffeine", "Pill", unit: "pill", dose: 2, strength: 100, strengthUnit: "mg"), now: now)
  },
  MatchCase("saveIntakeProduct, nicotine", [.saveIntakeProduct]) { p, _ in
    try p.saveIntakeProduct(product("nicotine", "Pouch", unit: "pouch", dose: 1, strength: nil, strengthUnit: nil), now: now)
  },
  MatchCase("saveIntakeProduct, nicotine late within", [.saveIntakeProduct]) { p, _ in
    try p.saveIntakeProduct(
      IntakeProductInput(
        substance: "nicotine", name: "Pouch", unit: "pouch", defaultDose: 1, strength: 6, strengthUnit: "mg", lateWithinHours: 7.5),
      now: now)
  },
  MatchCase("saveIntakeProduct, logged", [.saveIntakeProduct], seed: supplements) { p, ids in
    try p.saveIntakeProduct(
      IntakeProductInput(id: ids["d"]!, substance: "supplement", name: "Vitamin D3", unit: "dose", defaultDose: 1, strength: 50, strengthUnit: "µg"),
      now: now)
  },
  MatchCase("saveIntakeProduct, only new logs", [.saveIntakeProduct], seed: supplements) { p, ids in
    try p.saveIntakeProduct(
      IntakeProductInput(id: ids["d"]!, substance: "supplement", name: "Vitamin D3", unit: "dose", defaultDose: 1, strength: 50, strengthUnit: "µg"),
      fixPast: false, now: now)
  },
  MatchCase("logIntake", [.logIntake], seed: supplements) { p, ids in
    let d = try p.writer.read { try Readouts.intakeProducts($0) }.first { $0.id == ids["d"]! }!
    _ = try p.logIntake(product: d, at: ago(0.25), dose: 1.5, now: now)
  },
  MatchCase("deleteIntake", [.deleteIntake], seed: supplements) { p, ids in try p.removeLog(kind: .intake, id: ids["dlog"]!, now: now) },
  MatchCase("setLogTime, intake", [.setLogTime], seed: supplements) { p, ids in
    try p.setLogTime(kind: .intake, id: ids["dlog"]!, at: ago(2), day: today, now: now)
  },
  MatchCase("setLogTime, food", [.setLogTime], seed: meal) { p, ids in
    let day = FoodDay.addDays(today, -1)
    try p.setLogTime(kind: .food, id: ids["entry"]!, at: isoString(ms: FoodDay.zonedToUtcMs(day, 19, 0)), day: day, now: now)
  },
  MatchCase("saveSubstanceFood, drink", [.saveSubstanceFood]) { p, _ in
    try p.saveSubstanceFood(
      SubstanceFoodInput(substance: "alcohol", name: "Beer", serving: 330, abv: 4.7, kcal100: 43, kcalAuto: true, protein100: 0.5, carbs100: 3.5, fat100: 0, micros: []),
      now: now)
  },
  MatchCase("saveSubstanceFood, logged", [.saveSubstanceFood], seed: { p, ids in
    let beer = SubstanceFoodInput(substance: "alcohol", name: "Beer", serving: 330, abv: 4.7, kcal100: 43, kcalAuto: true, protein100: 0.5, carbs100: 3.5, fat100: 0, micros: [])
    try p.saveSubstanceFood(beer, now: now)
    ids["beer"] = beer.id
    _ = try p.logEntry(day: today, name: "Beer", mealId: nil, items: [MealItemInput(foodId: beer.id, grams: 330)], exactAt: ago(1), now: now)
  }) { p, ids in
    try p.saveSubstanceFood(
      SubstanceFoodInput(id: ids["beer"]!, substance: "alcohol", name: "Lager", serving: 500, abv: 5.2, kcal100: 45, kcalAuto: false, protein100: 0.4, carbs100: 3.6, fat100: 0, micros: []),
      now: now)
  },
  MatchCase("saveSubstanceFood, supplement", [.saveSubstanceFood]) { p, _ in
    try p.saveSubstanceFood(
      SubstanceFoodInput(substance: "supplement", name: "Fish oil", serving: 1.25, abv: nil, kcal100: 900, kcalAuto: false, protein100: 0, carbs100: 0, fat100: 100, micros: []),
      now: now)
  },
  MatchCase("setSupplementSwitches, product", [.setSupplementSwitches], seed: supplements) { p, ids in
    try p.setSupplementSwitches(
      kind: "product", id: ids["d"]!, affectsSleepHours: 15.5, halfLifeHours: 12.25, positive: false, inInsights: false, now: now)
  },
  MatchCase("setSupplementSwitches, food", [.setSupplementSwitches], seed: supplements) { p, ids in
    try p.setSupplementSwitches(
      kind: "food", id: ids["oil"]!, affectsSleepHours: 2, halfLifeHours: nil, positive: true, inInsights: false, now: now)
  },
  MatchCase("deleteSubstance, product", [.deleteSubstance], seed: supplements) { p, ids in try p.deleteSubstance(kind: "product", id: ids["d"]!, now: now) },
  MatchCase("deleteSubstance, food", [.deleteSubstance], seed: supplements) { p, ids in try p.deleteSubstance(kind: "food", id: ids["oil"]!, now: now) },
  MatchCase("setSubstanceArchived, restored", [.setSubstanceArchived], seed: { p, ids in
    try supplements(p, &ids)
    try p.deleteSubstance(kind: "product", id: ids["d"]!, now: now)
  }) { p, ids in try p.restoreSubstance(kind: "product", id: ids["d"]!, now: now) },
  MatchCase("startNight", [.startNight]) { p, _ in _ = try p.startNight(at: now.addingTimeInterval(-3600), now: now) },
  MatchCase("endNight", [.endNight, .settleNight], seed: { p, ids in try night(p, &ids, end: false) }) { p, ids in try p.endNight(id: ids["night"]!, now: now) },
  MatchCase("resumeNight", [.resumeNight], seed: { p, ids in try night(p, &ids) }) { p, ids in try p.resumeNight(id: ids["night"]!, now: now) },
  MatchCase("confirmNight ok", [.confirmNight], seed: { p, ids in try night(p, &ids) }) { p, ids in try p.confirmNight(id: ids["night"]!, action: "ok", now: now) },
  MatchCase("confirmNight, a time", [.confirmNight, .settleNight], seed: { p, ids in try night(p, &ids) }) { p, ids in
    try p.confirmNight(id: ids["night"]!, action: "time", endAt: isoString(ms: Double(ids["boundary"]!)! + 2 * 3_600_000), now: now)
  },
  MatchCase("confirmNight, no sleep", [.confirmNight, .settleNight], seed: { p, ids in try night(p, &ids) }) { p, ids in
    try p.confirmNight(id: ids["night"]!, action: "no_sleep", endAt: isoString(ms: Double(ids["boundary"]!)! + 30 * 60_000), now: now)
  },
  MatchCase("deleteNight", [.deleteNight], seed: { p, ids in try night(p, &ids) }) { p, ids in try p.deleteNight(id: ids["night"]!, now: now) },
]

private let supplementCases: [MatchCase] = [
  MatchCase("setRoutineItems", [.setRoutineItems], seed: supplements) { p, ids in
    try p.placeSupplement(ItemRef(productId: ids["d"]!, foodId: nil), .pm, now: now)
  },
  MatchCase("setRoutineItems, emptied", [.setRoutineItems], seed: supplements) { p, _ in try p.setRoutineItems(routine: "am", items: [], now: now) },
  MatchCase("setRoutineSchedule", [.setRoutineSchedule], seed: supplements) { p, ids in
    try p.setRoutineSchedule(ItemRef(productId: ids["d"]!, foodId: nil), everyDays: 3.5, startDay: today, now: now)
  },
  MatchCase("setRoutineSchedule, daily", [.setRoutineSchedule], seed: { p, ids in
    try supplements(p, &ids)
    try p.setRoutineSchedule(ItemRef(productId: nil, foodId: ids["oil"]!), everyDays: 2, startDay: today, now: now)
  }) { p, ids in try p.setRoutineSchedule(ItemRef(productId: nil, foodId: ids["oil"]!), everyDays: nil, startDay: today, now: now) },
  MatchCase("skipRoutine", [.skipRoutine], seed: supplements) { p, ids in
    try p.skipRoutine(ItemRef(productId: nil, foodId: ids["oil"]!), routine: "am", day: today, now: now)
  },
  MatchCase("unskipRoutine", [.unskipRoutine], seed: { p, ids in
    try supplements(p, &ids)
    try p.skipRoutine(ItemRef(productId: ids["d"]!, foodId: nil), routine: "am", day: today, now: now)
  }) { p, ids in try p.unskipRoutine(ItemRef(productId: ids["d"]!, foodId: nil), routine: "am", day: today, now: now) },
  MatchCase("saveSupplementDaily", [.saveSupplementDaily], seed: { p, ids in
    try supplements(p, &ids)
    try p.placeSupplement(ItemRef(productId: nil, foodId: ids["oil"]!), .both, now: now)
    try p.placeSupplement(ItemRef(productId: ids["d"]!, foodId: nil), .pm, now: now)
  }) { p, _ in try p.saveSupplementDaily(true, now: now) },
]

/// Each Settings save on a new account (no profile row yet) and again on one that has it.
private let settingsSaves: [(String, OutboxKind, @Sendable (LocalDatabase) throws -> Void)] = [
  ("saveProfile", .saveProfile, { try $0.saveProfile(sex: "male", birthDate: "1990-05-17", heightCm: 180.5, now: now) }),
  ("saveRestAfterLastSet", .saveRestAfterLastSet, { try $0.saveRestAfterLastSet(true, now: now) }),
  ("saveMicrosMarker", .saveMicrosMarker, { try $0.saveMicrosMarker(true, now: now) }),
  ("saveSubstanceSwitches", .saveSubstanceSwitches, { try $0.saveSubstanceSwitches(caffeine: false, nicotine: true, nightOut: false, supplements: false, now: now) }),
  ("saveAlcoholOnSubstances", .saveAlcoholOnSubstances, { try $0.saveAlcoholOnSubstances(true, now: now) }),
  ("saveTodayLists", .saveTodayLists, { try $0.saveTodayLists(amUntil: 780, pmFrom: nil, now: now) }),
  ("saveAccentColor", .saveAccentColor, { try $0.saveAccentColor("#336699", now: now) }),
  ("saveSupplementDaily", .saveSupplementDaily, { try $0.saveSupplementDaily(true, now: now) }),
  ("saveShowRir", .saveShowRir, { try $0.saveShowRir(true, now: now) }),
  ("saveShowPhotos", .saveShowPhotos, { try $0.saveShowPhotos(false, now: now) }),
  ("saveShowBloodPressure", .saveShowBloodPressure, { try $0.saveShowBloodPressure(true, now: now) }),
  ("saveCaffeineFreeLevel", .saveCaffeineFreeLevel, { try $0.saveCaffeineFreeLevel(.conservative, now: now) }),
  ("saveCaffeineHalfLife", .saveCaffeineHalfLife, { try $0.saveCaffeineHalfLife(.own, ownH: 5.25, now: now) }),
  ("keepCaffeineHalfLife", .keepCaffeineHalfLife, { _ = try $0.keepCaffeineHalfLife(5.5, now: now) }),
]

private let settingsCases: [MatchCase] =
  settingsSaves.map { name, kind, save in MatchCase("\(name), new account", [kind]) { p, _ in try save(p) } }
  + settingsSaves.map { name, kind, save in
    MatchCase("\(name), saved before", [kind], seed: { p, _ in try p.saveProfile(sex: "female", birthDate: nil, heightCm: 170, now: now) }) {
      p, _ in try save(p)
    }
  }

private let photoCases: [MatchCase] = [
  MatchCase("savePhoto", [.savePhoto]) { p, _ in
    var ids = Ids()
    try photo(p, &ids)
  },
  MatchCase("deletePhoto", [.deletePhoto], seed: photo) { p, ids in _ = try p.deletePhoto(id: ids["photo"]!, now: now) },
  MatchCase("removePhotoFiles", [.removePhotoFiles, .addWeight]) { p, _ in
    // A discarded photo save queues its files' removal; a weigh-in makes a row to compare.
    var ids = Ids()
    try photo(p, &ids)
    // Step 1's Discard put the server's copy back (none): the row goes.
    _ = try p.deletePhoto(id: ids["photo"]!, now: now)
    _ = try p.addWeight(kg: 80, measuredAt: ago(1), now: now)
  },
  MatchCase("savePhotoSettings", [.savePhotoSettings]) { p, _ in
    try p.savePhotoSettings(
      poses: ["front", "Side left", "front"], weekday: 3, frequency: .biweekly, secondWeekday: 4, cycleStart: FoodDay.addDays(today, -FoodDay.weekdayIndex(today)),
      reminderTime: "07:30", now: now)
  },
  // A photo day on Sunday 22 Nov, the day the golden was recorded: the
  // weekdays are in the rows, so the real date's would differ each day.
  MatchCase("postponePhotoDay", [.postponePhotoDay], seed: { p, _ in
    let weekday = FoodDay.weekdayIndex(photoDay) + 1
    try p.savePhotoSettings(poses: ["front"], weekday: weekday, frequency: .weekly, secondWeekday: weekday == 7 ? 1 : weekday + 1, cycleStart: nil, now: now)
  }) { p, _ in
    let moved = try p.postponePhotoDay(today: photoDay, skip: false, now: now)
    #expect(moved)
  },
]
