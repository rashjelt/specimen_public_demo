// Substances' writes: logs, nights out (a night's end re-days its food
// entries as the server's settle_night did); the Library's items, drinks
// and caffeine foods are in SubstanceLibraryWrites.swift. Each runs in one transaction on the
// phone's database; its triggers stamp deleted_at and keep the label history.
import Foundation
import GRDB
import HealthCore

/// A calorie-free item (Library).
public struct IntakeProductInput: Codable, Equatable, Sendable {
  public let id: String
  public let substance: String
  public let name: String
  public let unit: String
  public let default_dose: Double
  public let strength: Double?
  public let strength_unit: String?
  /// Pasted label contents per unit (calorie-free caffeine's nutrients).
  public let label: [Micro]
  /// A nicotine product's Late within hours (nil = the default). Other
  /// kinds keep theirs out of this save: a supplement's go by
  /// setSupplementSwitches.
  public let affects_sleep_hours: Double?

  public init(
    id: String = UUID().uuidString.lowercased(), substance: String, name: String, unit: String, defaultDose: Double,
    strength: Double?, strengthUnit: String?, label: [Micro] = [], lateWithinHours: Double? = nil
  ) {
    self.id = id
    self.substance = substance
    self.name = name
    self.unit = unit
    default_dose = defaultDose
    self.strength = strength
    strength_unit = strengthUnit
    self.label = label
    affects_sleep_hours = lateWithinHours
  }

  /// The content per unit its logs copy.
  var content: [Micro] {
    switch substance {
    case "supplement": return Intake.supplementContent(name: name, strength: strength, unit: strength_unit, label: label)
    case "caffeine": return Intake.caffeineContent(unit: unit, strength: strength, strengthUnit: strength_unit, label: label)
    default: return Intake.contentFromStrength(substance: substance, unit: unit, strength: strength, strengthUnit: strength_unit)
    }
  }
}

/// A drink or a caffeine food, per 100 ml.
public struct SubstanceFoodInput: Codable, Equatable, Sendable {
  public let id: String
  public let substance: String
  public let name: String
  public let unit: String?
  public internal(set) var serving: Double
  public let abv: Double?
  public let kcal_100g: Double
  public let kcal_auto: Bool
  public let protein_100g: Double
  public let carbs_100g: Double
  public let fat_100g: Double
  public let micros: [Micro]

  public init(
    id: String = UUID().uuidString.lowercased(), substance: String, name: String, serving: Double, abv: Double?, kcal100: Double,
    kcalAuto: Bool, protein100: Double, carbs100: Double, fat100: Double, micros: [Micro]
  ) {
    self.id = id
    self.substance = substance
    self.name = name
    unit = nil
    self.serving = serving
    self.abv = abv
    kcal_100g = kcal100
    kcal_auto = kcalAuto
    protein_100g = protein100
    carbs_100g = carbs100
    fat_100g = fat100
    self.micros = micros
  }

  /// The food's label (fiber isn't on the form: the saved one is kept).
  func label(fiber: Double?) -> FoodLabel {
    FoodLabel(
      name: name, unit: substance == "supplement" ? "g" : (unit ?? "ml"),
      per100: Per100(kcal: kcal_100g, protein: protein_100g, carbs: carbs_100g, fat: fat_100g, fiber: fiber),
      defaultGrams: serving, micros: micros, substance: substance, abv: abv, serving: serving, kcalAuto: kcal_auto)
  }
}

/// The input checks for Substances.
public enum SubstanceChecks {
  /// How far ahead a log may be stamped: a caffeine tap counts 30 min later.
  public static let maxAheadMs = 40 * 60_000.0

  static func logTime(_ iso: String, now: Date) throws -> String {
    guard let t = parseMs(iso) else { throw InputError(description: "Not a time") }
    if t > epochMs(now) + maxAheadMs { throw InputError(description: "That time is in the future") }
    return iso
  }
}

// MARK: - Local writes

extension LocalDatabase {
  /// Logs a calorie-free item at `at`, `dose` units
  /// (the product's default without one). Returns the entry's id.
  @discardableResult
  public func logIntake(
    product p: IntakeProduct, at: String, dose: Double? = nil, routine: String? = nil, now: Date = Date()
  ) throws -> String {
    let d = dose ?? p.defaultDose
    if !(d > 0 && d <= 10_000) { throw InputError(description: d == 0 ? "Nothing to log" : "Dose out of range") }
    if let e = LoggedInput.doseError(d) { throw InputError(description: e) }
    let takenAt = try SubstanceChecks.logTime(at, now: now)
    let id = UUID().uuidString.lowercased()
    let content = try Stored.json(p.content)
    let userId = userId
    try writer.write { db in
      let stamp = Stored.iso(now)
      try db.execute(
        sql: """
          INSERT INTO intake_entries (id, user_id, substance, product_id, name, unit, dose, content, strength, strength_unit,
            taken_at, created_at, routine, updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
          """,
        arguments: [
          id, userId, p.substance, p.id, p.name, p.unit, d, content, p.strength, p.strengthUnit, takenAt, stamp, routine, stamp,
        ])
    }
    return id
  }

  /// Logs a drink, caffeine food or supplement food at its exact time
  /// one serving per dose, on the
  /// food day `day` (the night's while it's on).
  @discardableResult
  public func logExact(food f: FoodItem, at: String, day: String, dose: Double = 1, routine: String? = nil, now: Date = Date())
    throws -> String
  {
    let at = try SubstanceChecks.logTime(at, now: now)
    let grams = (f.serving ?? f.defaultGrams ?? 100) * dose
    return try logEntry(
      day: day, name: f.name, mealId: nil, items: [MealItemInput(foodId: f.id, grams: grams)], routine: routine, exactAt: at,
      now: now)
  }

  /// Takes a Substances log back.
  public func removeLog(kind: SubstanceLogRow.Kind, id: String, now: Date = Date()) throws {
    if kind == .food { return try deleteEntry(id: id, now: now) }
    try writer.write { db in
      try db.execute(sql: "DELETE FROM intake_entries WHERE id = ?", arguments: [id])
    }
  }

  /// Corrects when a log was had. A food entry moves to
  /// its new time's food day `day`; it must lie in that day.
  public func setLogTime(kind: SubstanceLogRow.Kind, id: String, at: String, day: String, now: Date = Date()) throws {
    let at = try SubstanceChecks.logTime(at, now: now)
    if kind == .food && !FoodDay.inMealDay(day, at) { throw InputError(description: "That time isn't in its day") }
    try writer.write { db in
      if kind == .food {
        try db.execute(
          sql: "UPDATE food_entries SET eaten_at = ?, day = ?, updated_at = ? WHERE id = ?",
          arguments: [at, day, Stored.iso(now), id])
      } else {
        try db.execute(
          sql: "UPDATE intake_entries SET taken_at = ?, updated_at = ? WHERE id = ?", arguments: [at, Stored.iso(now), id])
      }
    }
  }

  // MARK: Nights out

  /// Starts a night out now or at `at`; its day is the
  /// food day it starts on. Returns its id.
  @discardableResult
  public func startNight(at: Date? = nil, now: Date = Date()) throws -> String {
    let startedAt = try SubstanceChecks.logTime(Stored.iso(at ?? now), now: now)
    let id = UUID().uuidString.lowercased()
    let day = FoodDay.foodDayKey(Timestamp.parse(startedAt)!)
    let userId = userId
    try writer.write { db in
      let stamp = Stored.iso(now)
      try db.execute(
        sql: """
          INSERT INTO nights (id, user_id, day, started_at, no_sleep, created_at, updated_at, change_xid)
          VALUES (?, ?, ?, ?, 0, ?, ?, 0)
          """, arguments: [id, userId, day, startedAt, stamp, stamp])
    }
    return id
  }

  /// The night's end, and food from 04:00 until the end to the night's
  /// day, food after it back to the next day. Returns the entries it moved.
  @discardableResult
  static func settleNight(_ db: Database, id: String, endAt: Double, source: String, boundary: Double) throws -> [String] {
    let moves = try settleMoves(db, id: id, endAt: endAt, boundary: boundary)
    try db.execute(
      sql: "UPDATE nights SET end_at = ?, end_source = ? WHERE id = ?", arguments: [isoString(ms: endAt), source, id])
    for (entry, to) in moves { try db.execute(sql: "UPDATE food_entries SET day = ? WHERE id = ?", arguments: [to, entry]) }
    return moves.map(\.id)
  }

  /// The entries settleNight moves, and the day each goes to.
  static func settleMoves(_ db: Database, id: String, endAt: Double, boundary: Double) throws -> [(id: String, day: String)] {
    guard let day = try String.fetchOne(db, sql: "SELECT day FROM nights WHERE id = ?", arguments: [id]) else { return [] }
    let next = FoodDay.addDays(day, 1)
    return try Row.fetchAll(
      db, sql: "SELECT id, day, eaten_at FROM food_entries WHERE day IN (?, ?) AND eaten_at IS NOT NULL", arguments: [day, next]
    ).compactMap { r in
      guard let t = parseMs(r["eaten_at"]) else { return nil }
      let d: String = r["day"]
      if d == next && t >= boundary && t < endAt { return (r["id"], day) }
      if d == day && t >= max(boundary, endAt) && t < boundary + Stats.dayMs { return (r["id"], next) }
      return nil
    }
  }

  /// Your End tap: the night ends now (never before its
  /// start); the food days follow it until a sleep onset is known.
  public func endNight(id: String, now: Date = Date()) throws {
    try writer.write { db in
      guard let r = try Row.fetchOne(db, sql: "SELECT day, started_at, ended_at, end_source FROM nights WHERE id = ?", arguments: [id])
      else { throw InputError(description: "That night out no longer exists") }
      let at = isoString(ms: max(epochMs(now), parseMs(r["started_at"]) ?? 0))
      try db.execute(sql: "UPDATE nights SET ended_at = ? WHERE id = ? AND ended_at IS NULL", arguments: [at, id])
      let source: String? = r["end_source"]
      guard source != "sleep", source != "manual" else { return }
      try Self.settleNight(db, id: id, endAt: parseMs(at)!, source: "tap", boundary: NightsOut.boundary(r["day"]))
    }
  }

  /// The morning after: OK keeps the end; "time" or
  /// "no_sleep" sets it by hand (never before the start), food days follow,
  /// and a night without sleep stays out of the sleep and HRV outcomes.
  public func confirmNight(id: String, action: String, endAt: String? = nil, now: Date = Date()) throws {
    guard ["ok", "time", "no_sleep"].contains(action) else { throw InputError(description: "Not an answer") }
    try writer.write { db in
      guard let r = try Row.fetchOne(db, sql: "SELECT day, started_at FROM nights WHERE id = ?", arguments: [id])
      else { throw InputError(description: "That night out no longer exists") }
      if action != "ok" {
        guard let endAt, let picked = parseMs(try SubstanceChecks.logTime(endAt, now: now)) else {
          throw InputError(description: "Not a time")
        }
        let endMs = max(picked, parseMs(r["started_at"]) ?? picked)
        try Self.settleNight(db, id: id, endAt: endMs, source: "manual", boundary: NightsOut.boundary(r["day"]))
      }
      try db.execute(
        sql: "UPDATE nights SET confirmed_at = ?, no_sleep = ? WHERE id = ?", arguments: [Stored.iso(now), action == "no_sleep", id])
    }
  }

  /// Still out after it ended (3 h without a log, or End by mistake):
  /// carry on from now.
  public func resumeNight(id: String, now: Date = Date()) throws {
    try writer.write { db in
      try db.execute(
        sql: """
          UPDATE nights SET ended_at = NULL, resumed_at = ?, end_at = NULL, end_source = NULL
          WHERE id = ? AND (end_source IS NULL OR end_source IN ('tap', 'auto'))
          """, arguments: [Stored.iso(now), id])
    }
  }

  /// Deletes a night out: what was logged stays; food
  /// after 04:00 goes back to the next day.
  public func deleteNight(id: String, now: Date = Date()) throws {
    try writer.write { db in try Self.deleteNight(db, id: id) }
  }

  static func deleteNight(_ db: Database, id: String) throws {
    guard let day = try String.fetchOne(db, sql: "SELECT day FROM nights WHERE id = ?", arguments: [id]) else { return }
    let boundary = NightsOut.boundary(day)
    try settleNight(db, id: id, endAt: boundary, source: "manual", boundary: boundary)
    try db.execute(sql: "DELETE FROM nights WHERE id = ?", arguments: [id])
  }
}
