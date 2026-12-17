// Supplements on the phone (step 5b): the AM/PM/No list items, schedules
// and skips read from the local database, each supplement with its line,
// the logs that fill the circles, and the writes: a list saved whole, a
// schedule, a skip and its undo.
import Foundation
import GRDB
import HealthCore

/// A supplement on the tab: calorie-free (the intake log) or with calories (a food).
public struct Supplement: Sendable, Equatable, Identifiable {
  public let ref: ItemRef
  public let name: String
  /// "25 µg", "3 nutrients", "No strength set", "9 kcal per dose".
  public let sub: String
  public let product: IntakeProduct?
  public let food: FoodItem?
  public var id: String { ref.key }

  public init(product p: IntakeProduct) {
    ref = .product(p.id)
    name = p.name
    product = p
    food = nil
    if let s = p.strength, let u = p.strengthUnit {
      sub = "\(Format.kg(s)) \(u)"
    } else {
      sub = p.content.count > 1 ? "\(p.content.count) nutrients" : "No strength set"
    }
  }

  public init(food f: FoodItem) {
    ref = .food(f.id)
    name = f.name
    product = nil
    food = f
    sub = "\(Format.metric(f.per100.kcal * Self.doseGrams(f) / 100)) kcal per dose"
  }

  /// One dose of a supplement food: its serving (a capsule).
  public static func doseGrams(_ f: FoodItem) -> Double { f.serving ?? f.defaultGrams ?? 1 }

  /// Supplements sorted by name (toSupps).
  public static func all(products: [IntakeProduct], foods: [FoodItem]) -> [Supplement] {
    (products.filter { $0.substance == "supplement" }.map(Supplement.init(product:))
      + foods.filter { $0.substance == "supplement" }.map(Supplement.init(food:)))
      .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
  }

  /// The Library's line.
  public var libraryDetail: String {
    if let p = product {
      let strength = p.strength.flatMap { s in p.strengthUnit.map { "\(Format.kg(s)) \($0)" } }
      let counts: String? =
        p.content.count > 1
        ? "\(p.content.count) nutrients from the label"
        : p.content.first.map { "counts as \($0.name) \(Format.amount($0.amount)) \($0.unit)" }
      return [strength ?? (p.content.isEmpty ? "no strength set" : nil), counts].compactMap { $0 }.joined(separator: ", ")
    }
    guard let f = food else { return "" }
    let g = Self.doseGrams(f)
    let micros = f.micros.prefix(2).map { "\($0.name) \(Format.amount($0.amount * g / 100)) \($0.unit)" }
    return (["per dose (\(Format.kg(g)) g)", "\(Format.metric(f.per100.kcal * g / 100)) kcal"] + micros).joined(separator: ", ")
  }
}

/// The lists, schedules and skips (all supplements, hidden ones too).
public struct RoutineData: Sendable, Equatable {
  public var items: [RoutineItem] = []
  public var schedules: [Schedule] = []
  public var skips: [RoutineSkip] = []
  public init() {}
}

extension SubstancesHome {
  /// Every supplement to tap (not hidden), by name.
  public var supplements: [Supplement] { Supplement.all(products: products, foods: foods) }

  /// The item's As needed status line. None when its own Affects sleep is
  /// off, even when it shares its name with an item that has it on.
  public func lateLine(_ s: Supplement) -> String? {
    guard (s.product?.affectsSleepHours ?? s.food?.affectsSleepHours) != nil else { return nil }
    return lateLines[NightSummaries.supplementKey(s.name)]
  }

  /// List items of supplements still in the library.
  public var lists: [RoutineItem] {
    let s = supplements
    return routine.items.filter { i in s.contains { $0.ref.same(i.ref) } }
  }

  /// Supplement logs as the circles read them (toRoutineLogs), each on
  /// its food day (an intake log on the night's day while it's on).
  public func routineLogs(now: Date) -> [RoutineLog] {
    let foods = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let intake = intakeLogs.filter { $0.substance == "supplement" }.map { e in
      RoutineLog(
        id: e.id, kind: .intake, routine: e.routine, day: dayOf(parseMs(e.takenAt) ?? 0, now: now), at: e.takenAt,
        productId: e.productId, foodIds: [], doses: e.dose)
    }
    let food = foodLogs.filter { e in
      e.eatenAt != nil && Intake.isSupplementEntry(e.items.map(\.substance))
    }.map { e in
      RoutineLog(
        id: e.id, kind: .food, routine: e.routine, day: e.day, at: e.eatenAt!, productId: nil, foodIds: e.items.compactMap(\.foodId),
        doses: e.items.reduce(0) { s, i in
          guard let serving = i.foodId.flatMap({ foods[$0] })?.serving, serving > 0 else { return s + 1 }
          return s + jsRound(i.grams / serving)
        })
    }
    return intake + food
  }
}

extension Readouts {
  static func routineData(_ db: Database) throws -> RoutineData {
    func ref(_ r: Row) -> ItemRef { ItemRef(productId: r["product_id"], foodId: r["food_id"]) }
    var out = RoutineData()
    out.items = try Row.fetchAll(db, sql: "SELECT * FROM intake_routine_items ORDER BY position, id").map { r in
      RoutineItem(id: r["id"], routine: r["routine"], position: r["position"], ref: ref(r))
    }
    out.schedules = try Row.fetchAll(db, sql: "SELECT * FROM intake_routine_schedules ORDER BY id").map { r in
      Schedule(id: r["id"], ref: ref(r), everyDays: r["every_days"], startDay: r["start_day"])
    }
    // A skip whose item was purged keeps only its name: not on any list.
    out.skips = try Row.fetchAll(
      db, sql: "SELECT * FROM intake_routine_skips WHERE product_id IS NOT NULL OR food_id IS NOT NULL ORDER BY day, id"
    ).map { r in
      RoutineSkip(id: r["id"], ref: ref(r), routine: r["routine"], day: r["day"])
    }
    return out
  }
}

// MARK: - Local writes

extension LocalDatabase {
  static func isDay(_ s: String) -> Bool { s.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil }

  /// Saves a list as a whole: items left out leave
  /// it, the rest take their order. What was logged stays.
  public func setRoutineItems(routine: String, items: [RoutineItem], now: Date = Date()) throws {
    let userId = userId
    try writer.write { db in try Self.setRoutineItems(db, userId: userId, routine: routine, items: items, now: now) }
  }

  static func setRoutineItems(_ db: Database, userId: String, routine: String, items: [RoutineItem], now: Date) throws {
    guard Routine.lists.contains(routine) else { throw InputError(description: "Bad list") }
    if items.count > 200 { throw InputError(description: "Too many items") }
    for i in items where (i.ref.productId == nil) == (i.ref.foodId == nil) { throw InputError(description: "Bad item") }
    let before = try String.fetchAll(db, sql: "SELECT id FROM intake_routine_items WHERE routine = ?", arguments: [routine])
    let stamp = Stored.iso(now)
    let keep = Set(items.map(\.id))
    for id in before where !keep.contains(id) {
      try db.execute(sql: "DELETE FROM intake_routine_items WHERE id = ?", arguments: [id])
    }
    for (k, i) in items.enumerated() {
      try db.execute(
        sql: """
          INSERT INTO intake_routine_items (id, user_id, routine, product_id, food_id, position, created_at, updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)
          ON CONFLICT (id) DO UPDATE SET routine = excluded.routine, position = excluded.position, updated_at = excluded.updated_at
          """, arguments: [i.id, userId, routine, i.ref.productId, i.ref.foodId, k, stamp, stamp])
    }
  }

  /// Puts a supplement on AM, PM, Both, As needed or No list: each list
  /// that changes is saved whole, all in one transaction (Both's AM never
  /// without its PM).
  public func placeSupplement(_ ref: ItemRef, _ placement: Placement, now: Date = Date()) throws {
    let userId = userId
    try writer.write { db in try Self.placeSupplement(db, userId: userId, ref, placement, now: now) }
  }

  static func placeSupplement(_ db: Database, userId: String, _ ref: ItemRef, _ placement: Placement, now: Date) throws {
    let items = try Readouts.routineData(db).items
    let changed = Routine.placeItem(items, ref, placement) { UUID().uuidString.lowercased() }
    for r in Routine.lists {
      if let list = changed[r] { try setRoutineItems(db, userId: userId, routine: r, items: list, now: now) }
    }
  }

  /// How often a supplement is due: nil = daily,
  /// else every X days (1.5–60, as typed) counted from `startDay`.
  public func setRoutineSchedule(_ ref: ItemRef, everyDays: Double?, startDay: String, now: Date = Date()) throws {
    let userId = userId
    try writer.write { db in
      try Self.setRoutineSchedule(db, userId: userId, ref, everyDays: everyDays, startDay: startDay, onlyIfChanged: false, now: now)
    }
  }

  /// `onlyIfChanged`: an item saved with the How often it already has
  /// keeps its schedule, so its days still count from its first start.
  static func setRoutineSchedule(
    _ db: Database, userId: String, _ ref: ItemRef, everyDays: Double?, startDay: String, onlyIfChanged: Bool, now: Date
  ) throws {
    if (ref.productId == nil) == (ref.foodId == nil) { throw InputError(description: "Bad item") }
    guard isDay(startDay) else { throw InputError(description: "Bad day") }
    // Kept as typed and checked as typed (docs/audit-save-failures-plan.md step 3).
    let every = everyDays
    if let every, !(every >= Routine.minEveryDays && every <= Routine.maxEveryDays) {
      throw InputError(description: "Interval out of range")
    }
    let column = ref.productId != nil ? "product_id" : "food_id"
    if onlyIfChanged {
      let stored = try Row.fetchOne(
        db, sql: "SELECT every_days FROM intake_routine_schedules WHERE \(column) = ?", arguments: [ref.key])
      if stored.map({ $0["every_days"] as Double }) == every { return }
    }
    try db.execute(sql: "DELETE FROM intake_routine_schedules WHERE \(column) = ?", arguments: [ref.key])
    if let every {
      let stamp = Stored.iso(now)
      try db.execute(
        sql: """
          INSERT INTO intake_routine_schedules (id, user_id, product_id, food_id, every_days, start_day, created_at, updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)
          """, arguments: [UUID().uuidString.lowercased(), userId, ref.productId, ref.foodId, every, startDay, stamp, stamp])
    }
  }

  /// Not taken today on that list (swipe left). Already
  /// skipped does nothing.
  public func skipRoutine(_ ref: ItemRef, routine: String, day: String, now: Date = Date()) throws {
    guard Routine.routines.contains(routine), Self.isDay(day) else { throw InputError(description: "Bad list") }
    let column = ref.productId != nil ? "product_id" : "food_id"
    let id = UUID().uuidString.lowercased()
    let userId = userId
    try writer.write { db in
      let there = try Bool.fetchOne(
        db, sql: "SELECT EXISTS (SELECT 1 FROM intake_routine_skips WHERE routine = ? AND day = ? AND \(column) = ?)",
        arguments: [routine, day, ref.key]) ?? false
      if there { return }
      let stamp = Stored.iso(now)
      try db.execute(
        sql: """
          INSERT INTO intake_routine_skips (id, user_id, routine, product_id, food_id, day, created_at, updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)
          """, arguments: [id, userId, routine, ref.productId, ref.foodId, day, stamp, stamp])
    }
  }

  /// Undo a skip.
  public func unskipRoutine(_ ref: ItemRef, routine: String, day: String, now: Date = Date()) throws {
    guard Routine.routines.contains(routine), Self.isDay(day) else { throw InputError(description: "Bad list") }
    let column = ref.productId != nil ? "product_id" : "food_id"
    try writer.write { db in
      try db.execute(
        sql: "DELETE FROM intake_routine_skips WHERE routine = ? AND day = ? AND \(column) = ?", arguments: [routine, day, ref.key])
    }
  }
}
