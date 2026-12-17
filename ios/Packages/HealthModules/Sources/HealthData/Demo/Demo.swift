// Demo mode (docs/demo-mode-plan.md): a year of made-up data for a made-up
// woman, saved through the app's own writes, as if each log was
// made at its moment. Made in memory (a year of single writes on the disk
// waits for each to be flushed), then copied into the demo's own database
// folder. Its "server" answers every write "saved" and sends nothing.
import Foundation
import GRDB
import HealthCore

public enum Demo {
  /// The demo's made-up user: its own database folder on the phone.
  public static let userId = "de300000-0000-4000-8000-000000000000"
  public static var user: SignedInUser { SignedInUser(id: userId, email: nil) }

  /// Her gym days a week, the demo's gym frequency (5 since 2026-11-29;
  /// the app's default of 4 showed her more sessions than its goal).
  public static var gymDaysPerWeek: Int { DemoProfile.woman.gymWeekdays.count }

  /// Makes the year ending `now` and opens it as the demo's database (any
  /// earlier demo's is replaced). She has no progress photos (2026-12-17).
  public static func make(foodTables: FoodTablesFile, now: Date = Date()) throws -> LocalDatabase {
    let memory = try LocalDatabase(userId: userId, writer: DatabaseQueue())
    try fill(memory, foodTables: foodTables, now: now)
    try LocalDatabase.delete(userId: userId)
    let disk = try LocalDatabase(userId: userId)
    try memory.writer.backup(to: disk.writer)
    try memory.close()
    return disk
  }

  /// Fills a new, empty database with her year (DemoDataTests run it in
  /// memory).
  static func fill(_ database: LocalDatabase, foodTables: FoodTablesFile, now: Date) throws {
    let p = DemoProfile.woman
    let nowMs = epochMs(now)
    let today = FoodDay.foodDayKey(now)
    let table = try DemoLibrary.tableFoods(foodTables)
    let year = DemoYear(
      p, today: today, now: now, per100: table.mapValues(\.per100), drinks: DemoLibrary.drinks.map(DemoLibrary.serving))

    // The ring's rows, as the phone's Oura fetch would keep them.
    let user = database.userId
    let oura = try JSONSerialization.data(withJSONObject: year.ouraRows(user: user, nowMs: nowMs))
    let connection = try JSONSerialization.data(withJSONObject: [year.ouraConnection(user: user, nowMs: nowMs)])
    let rows = [
      "oura_daily": try MirrorRows.decode(oura, table: MirrorSchema.table("oura_daily")!),
      "oura_connection": try MirrorRows.decode(connection, table: MirrorSchema.table("oura_connection")!),
    ]
    try database.writer.write { try ServerDownloads.insert(rows, into: $0) }

    let start = Date(timeIntervalSince1970: (year.days[0].wakeMs - 3_600_000) / 1000)
    let lib = try DemoLibrary.make(p, in: database, table: table, today: today, now: start)
    // No photos (2026-12-17), so Show Progress photos is off: with it on, a
    // photo day is always due and Today and Body would show photo rows.
    try database.saveShowPhotos(false, now: start)
    for d in year.days {
      try log(d, year: year, lib: lib, in: database, nowMs: nowMs)
    }
    _ = try database.settleRecentNights(now: now)
  }

  /// One day's logs, each at its own moment.
  static func log(_ d: DemoDay, year: DemoYear, lib: DemoLibrary, in db: LocalDatabase, nowMs: Double) throws {
    func date(_ ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }
    func iso(_ ms: Double) -> String { isoString(ms: ms) }
    let minute = 60_000.0
    if let kcal = d.targetsFrom {
      try db.saveTargets(
        TargetsInput(dailyKcal: nil, dailyProteinG: year.p.proteinG, deficitKcal: Int(-kcal)), now: date(d.wakeMs - minute))
    }
    if let kg = d.weighIn { _ = try db.addWeight(kg: kg, measuredAt: iso(d.wakeMs + 5 * minute), now: date(d.wakeMs + 6 * minute)) }
    let am = [lib.vitaminD!, lib.creatine!, lib.multivitamin!]
    if let t = d.supplementsAm {
      for s in am { try db.logIntake(product: s, at: iso(t), routine: "am", now: date(t)) }
    } else if !d.isToday, d.wakeMs + 3 * 3_600_000 < nowMs {
      for s in am { try db.skipRoutine(.product(s.id), routine: "am", day: d.day, now: date(d.wakeMs + 3 * 3_600_000)) }
    }
    for t in d.coffee { try db.logIntake(product: lib.coffee, at: iso(t), now: date(t)) }
    for t in d.energy { try db.logIntake(product: lib.energy, at: iso(t), now: date(t)) }
    if !d.notLogged {
      for m in d.meals {
        let items = m.items.map { MealItemInput(foodId: lib.foods[$0.key]!, grams: $0.grams) }
        try db.logEntry(
          day: d.day, name: m.name, mealId: m.porridge ? lib.breakfastMeal : nil, items: items, chosenTime: date(m.at),
          now: date(m.at + 5 * minute))
      }
    }
    if let g = d.gym { try logGym(g.template, at: g.start, day: d, year: year, lib: lib, in: db) }
    func pouch(_ t: Double) throws { try db.logIntake(product: lib.pouch, at: iso(t), now: date(t)) }
    if let night = d.night {
      // The drinks, pouches and cigarettes in the order they were had.
      let id = try db.startNight(at: date(night.start), now: date(night.start))
      enum Had { case drink(Int), pouch, cigarette }
      let had =
        night.drinks.map { (at: $0.at, what: Had.drink($0.kind)) } + d.pouches.map { (at: $0, what: Had.pouch) }
        + d.cigarettes.map { (at: $0, what: Had.cigarette) }
      for h in had.sorted(by: { $0.at < $1.at }) {
        switch h.what {
        case .drink(let k): try db.logExact(food: lib.drinks[k], at: iso(h.at), day: d.day, now: date(h.at))
        case .pouch: try pouch(h.at)
        case .cigarette: try db.logIntake(product: lib.cigarette, at: iso(h.at), now: date(h.at))
        }
      }
      try db.endNight(id: id, now: date(night.end))
      // Confirmed the next morning, once she's up.
      let wake = d.index + 1 < year.days.count ? year.days[d.index + 1].wakeMs : d.bedMs + 8 * 3_600_000
      let morning = max(night.end + 9 * 3_600_000, wake + 10 * 60_000)
      if morning < nowMs { try db.confirmNight(id: id, action: "ok", now: date(morning)) }
    } else {
      for t in d.pouches { try pouch(t) }
    }
    for drink in d.dinnerDrinks { try db.logExact(food: lib.drinks[drink.kind], at: iso(drink.at), day: d.day, now: date(drink.at)) }
    if let t = d.melatonin { try db.logIntake(product: lib.melatonin, at: iso(t), now: date(t)) }
    if let t = d.supplementsPm {
      try db.logIntake(product: lib.magnesium, at: iso(t), routine: "pm", now: date(t))
    } else if !d.isToday, d.bedMs < nowMs {
      try db.skipRoutine(.product(lib.magnesium.id), routine: "pm", day: d.day, now: date(d.bedMs))
    }
    if let b = d.bloodPressure {
      try db.addBloodPressure(
        systolic: b.systolic, diastolic: b.diastolic, pulse: b.pulse, note: nil, measuredAt: iso(b.at), now: date(b.at))
    }
    // A day without logs: answered "Not logged" the next morning.
    if d.notLogged { try db.setFoodDayMark(day: d.day, status: .notLogged, now: date(d.wakeMs + 86_400_000)) }
    // Marked not logged that evening, her logs kept.
    if let m = d.dayMark {
      try db.setDayMarks(from: d.day, to: d.day, food: m.food, substances: m.substances, now: date(d.bedMs))
    }
  }
}
