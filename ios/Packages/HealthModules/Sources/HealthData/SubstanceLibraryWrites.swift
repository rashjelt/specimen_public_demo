// Substances' Library writes (split from SubstanceWrites.swift): the
// calorie-free items, drinks and caffeine foods, a supplement's switches,
// Restore and Delete. Each public method runs in one transaction; the
// static bodies let JointWrites run them inside a larger one.
import Foundation
import GRDB
import HealthCore

extension LocalDatabase {
  /// A calorie-free item: its logged entries take
  /// the new name, unit and strength (with `fixPast` false they keep what
  /// they were logged with), never a new dose or time.
  public func saveIntakeProduct(_ input: IntakeProductInput, fixPast: Bool = true, now: Date = Date()) throws {
    let a = try Self.checked(input)
    let userId = userId
    try writer.write { db in try Self.saveIntakeProduct(db, userId: userId, a, fixPast: fixPast, now: now) }
  }

  /// A calorie-free item as saved, or refused.
  static func checked(_ input: IntakeProductInput) throws -> IntakeProductInput {
    let name = try FoodChecks.text(input.name, 120, "Name")
    if !(input.default_dose > 0 && input.default_dose <= 10_000) { throw InputError(description: "Dose needed") }
    if let e = LoggedInput.doseError(input.default_dose) { throw InputError(description: e) }
    let units = input.substance == "supplement" ? Intake.supplementUnits : Intake.strengthUnits
    if let u = input.strength_unit, !units.contains(u) { throw InputError(description: "Bad strength unit") }
    if let s = input.strength, !(s >= 0 && s <= 1e6) { throw InputError(description: "Strength out of range") }
    if let e = LoggedInput.strengthError(input.strength) { throw InputError(description: e) }
    let nicotine = input.substance == "nicotine"
    if !nicotine && input.affects_sleep_hours != nil { throw InputError(description: "Late within is for nicotine") }
    if let e = LoggedInput.sleepHoursError(input.affects_sleep_hours) { throw InputError(description: e) }
    let strength = input.strength_unit == nil ? nil : input.strength
    return IntakeProductInput(
      id: input.id, substance: input.substance, name: name,
      unit: input.substance == "supplement" ? Intake.doseUnit : try FoodChecks.text(input.unit, 40, "Unit"),
      defaultDose: input.default_dose, strength: strength, strengthUnit: strength == nil ? nil : input.strength_unit,
      label: input.label, lateWithinHours: input.affects_sleep_hours)
  }

  /// saveIntakeProduct's body on an open write; `a` already `checked`.
  static func saveIntakeProduct(_ db: Database, userId: String, _ a: IntakeProductInput, fixPast: Bool, now: Date) throws {
    let content = try Stored.json(a.content)
    let stamp = Stored.iso(now)
    // A nicotine product's hours are its edit card's; anything else keeps
    // what setSupplementSwitches wrote.
    try db.execute(
      sql: """
        INSERT INTO intake_products (id, user_id, substance, name, unit, default_dose, content, strength, strength_unit, archived,
          position, created_at, deleted_at, updated_at, change_xid, affects_sleep_hours)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, (SELECT COALESCE(MAX(position) + 1, 0) FROM intake_products), ?, NULL, ?, 0, ?)
        ON CONFLICT (id) DO UPDATE SET substance = excluded.substance, name = excluded.name, unit = excluded.unit,
          default_dose = excluded.default_dose, content = excluded.content, strength = excluded.strength,
          strength_unit = excluded.strength_unit, updated_at = excluded.updated_at,
          affects_sleep_hours = CASE WHEN excluded.substance = 'nicotine' THEN excluded.affects_sleep_hours ELSE affects_sleep_hours END
        """,
      arguments: [
        a.id, userId, a.substance, a.name, a.unit, a.default_dose, content, a.strength, a.strength_unit, stamp, stamp,
        a.affects_sleep_hours,
      ])
    if fixPast {
      try db.execute(
        sql: "UPDATE intake_entries SET name = ?, unit = ?, content = ?, strength = ?, strength_unit = ? WHERE product_id = ?",
        arguments: [a.name, a.unit, content, a.strength, a.strength_unit, a.id])
    }
  }

  /// A drink or caffeine food: label edits apply
  /// to everything logged of it, or with `fixPast` false only to new logs;
  /// logged amounts never change.
  public func saveSubstanceFood(_ input: SubstanceFoodInput, fixPast: Bool = true, now: Date = Date()) throws {
    let args = try Self.checked(input)
    let userId = userId
    try writer.write { db in try Self.saveSubstanceFood(db, userId: userId, args, fixPast: fixPast, now: now) }
  }

  /// saveSubstanceFood's body on an open write, `args` already `checked`:
  /// the food's fiber (not on the form) is read here, inside the write.
  static func saveSubstanceFood(_ db: Database, userId: String, _ args: SubstanceFoodInput, fixPast: Bool, now: Date) throws {
    let fiber = try Double.fetchOne(db, sql: "SELECT fiber_100g FROM foods WHERE id = ?", arguments: [args.id])
    let food = try FoodChecks.label(args.label(fiber: fiber))
    try saveFood(db, userId: userId, id: args.id, food: food, fromLibrary: true, fixPast: fixPast, now: now)
  }

  /// A drink, caffeine food or supplement food as saved, or refused.
  static func checked(_ input: SubstanceFoodInput) throws -> SubstanceFoodInput {
    if !["alcohol", "caffeine", "supplement"].contains(input.substance) { throw InputError(description: "Bad kind") }
    if !(input.serving > 0 && input.serving <= 100_000) { throw InputError(description: "Amount needed") }
    if input.substance == "alcohol" && input.abv == nil { throw InputError(description: "ABV needed") }
    if let abv = input.abv, !(abv >= 0 && abv <= 100) { throw InputError(description: "ABV out of range") }
    if let e = LoggedInput.abvError(input.abv) { throw InputError(description: e) }
    let supplement = input.substance == "supplement"
    if supplement, let e = LoggedInput.doseWeightError(input.serving) { throw InputError(description: e) }
    // The serving is kept as typed (docs/audit-save-failures-plan.md step 3).
    return input
  }

  /// A supplement's Affects sleep: its late hours (nil = off), half-life
  /// (nil = none) and effect (positive = a sleep aid), and Show in
  /// Insights. Numbers are kept as typed: a bad value is refused, never
  /// rounded, and the row stays as it was.
  public func setSupplementSwitches(
    kind: String, id: String, affectsSleepHours: Double?, halfLifeHours: Double?, positive: Bool, inInsights: Bool,
    now: Date = Date()
  ) throws {
    let s = SupplementSwitchesInput(
      affectsSleepHours: affectsSleepHours, halfLifeHours: halfLifeHours, positive: positive, inInsights: inInsights)
    try Self.check(s)
    try writer.write { db in try Self.setSupplementSwitches(db, kind: kind, id: id, s) }
  }

  static func check(_ s: SupplementSwitchesInput) throws {
    if let e = LoggedInput.sleepHoursError(s.affectsSleepHours) { throw InputError(description: e) }
    if let e = LoggedInput.halfLifeError(s.halfLifeHours) { throw InputError(description: e) }
  }

  /// setSupplementSwitches' body on an open write, `s` already checked.
  static func setSupplementSwitches(_ db: Database, kind: String, id: String, _ s: SupplementSwitchesInput) throws {
    let table = kind == "food" ? "foods" : "intake_products"
    try db.execute(
      sql: "UPDATE \(table) SET affects_sleep_hours = ?, half_life_hours = ?, sleep_effect = ?, in_insights = ? WHERE id = ?",
      arguments: [s.affectsSleepHours, s.halfLifeHours, s.positive ? LoggedInput.positiveSleepEffect : nil, s.inInsights, id])
  }

  /// Library → Restore.
  public func restoreSubstance(kind: String, id: String, now: Date = Date()) throws {
    let table = kind == "food" ? "foods" : "intake_products"
    try writer.write { db in
      try db.execute(sql: "UPDATE \(table) SET archived = 0 WHERE id = ?", arguments: [id])
    }
  }

  /// Library → Delete: off every list and out of
  /// the library; what was logged keeps it.
  public func deleteSubstance(kind: String, id: String, now: Date = Date()) throws {
    let table = kind == "food" ? "foods" : "intake_products"
    let column = kind == "food" ? "food_id" : "product_id"
    try writer.write { db in
      try db.execute(sql: "DELETE FROM intake_routine_items WHERE \(column) = ?", arguments: [id])
      try db.execute(sql: "UPDATE \(table) SET archived = 1 WHERE id = ?", arguments: [id])
    }
  }
}
