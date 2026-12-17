// Supplements' AM, PM and As needed lists (step 5b) and
// the dose helpers: round checkmarks filled by a log of that item on that list today, skips,
// schedules (every X days), placements and the coming days. Pure, with
// fixture cases (RoutineFixtureTests).
import Foundation

/// What an item points to: a calorie-free supplement or a supplement food.
public struct ItemRef: Sendable, Hashable, Codable {
  public let productId: String?
  public let foodId: String?
  public init(productId: String?, foodId: String?) {
    self.productId = productId
    self.foodId = foodId
  }
  public static func product(_ id: String) -> ItemRef { ItemRef(productId: id, foodId: nil) }
  public static func food(_ id: String) -> ItemRef { ItemRef(productId: nil, foodId: id) }
  public func same(_ o: ItemRef) -> Bool { productId != nil ? productId == o.productId : foodId == o.foodId }
  /// The id of what it points to.
  public var key: String { productId ?? foodId ?? "" }
}

public struct RoutineItem: Sendable, Equatable, Identifiable {
  public let id: String
  /// "am", "pm" or "none" (No list).
  public var routine: String
  public var position: Int
  public let ref: ItemRef
  public init(id: String, routine: String, position: Int, ref: ItemRef) {
    self.id = id
    self.routine = routine
    self.position = position
    self.ref = ref
  }
}

/// A log, as far as the circles go.
public struct RoutineLog: Sendable, Equatable {
  public enum Kind: String, Sendable { case intake, food }
  public let id: String
  public let kind: Kind
  /// "am", "pm", "daily", or nil = As needed.
  public let routine: String?
  public let day: String
  public let at: String
  public let productId: String?
  public let foodIds: [String]
  public let doses: Double
  public init(id: String, kind: Kind, routine: String?, day: String, at: String, productId: String?, foodIds: [String], doses: Double) {
    self.id = id
    self.kind = kind
    self.routine = routine
    self.day = day
    self.at = at
    self.productId = productId
    self.foodIds = foodIds
    self.doses = doses
  }
}

public struct Schedule: Sendable, Equatable {
  public let id: String
  public let ref: ItemRef
  public let everyDays: Double
  public let startDay: String
  public init(id: String, ref: ItemRef, everyDays: Double, startDay: String) {
    self.id = id
    self.ref = ref
    self.everyDays = everyDays
    self.startDay = startDay
  }
}

public struct RoutineSkip: Sendable, Equatable {
  public let id: String
  public let ref: ItemRef
  public let routine: String
  public let day: String
  public init(id: String, ref: ItemRef, routine: String, day: String) {
    self.id = id
    self.ref = ref
    self.routine = routine
    self.day = day
  }
}

public enum Placement: String, Sendable, CaseIterable {
  case am, pm, both, asNeeded, none
}

public enum Routine {
  public static let routines = ["am", "pm"]
  public static let lists = ["am", "pm", "none"]
  public static let minEveryDays = 1.5
  public static let maxEveryDays = 60.0

  /// "AM", "PM", or "Daily" for AM with one Daily list.
  public static func label(_ r: String, daily: Bool) -> String {
    daily && r == "am" ? "Daily" : r == "am" ? "AM" : r == "pm" ? "PM" : r == "daily" ? "Daily" : r
  }
  public static func shown(daily: Bool) -> [String] { daily ? ["am"] : routines }
  /// What a tick on list `r` is logged as.
  public static func logRoutine(_ r: String, daily: Bool) -> String { daily && r == "am" ? "daily" : r }
  public static func logOnList(_ log: String?, _ r: String) -> Bool { log == r || (r == "am" && log == "daily") }

  static func logIs(_ log: RoutineLog, _ ref: ItemRef) -> Bool {
    if let p = ref.productId { return log.kind == .intake && log.productId == p }
    return log.kind == .food && log.foodIds.contains(ref.foodId ?? "")
  }

  /// The latest of the logs (a later one in the list wins a tie).
  static func latest(_ logs: [RoutineLog]) -> RoutineLog? {
    logs.reduce(nil as RoutineLog?) { a, b in
      guard let a else { return b }
      return (parseMs(b.at) ?? 0) >= (parseMs(a.at) ?? 0) ? b : a
    }
  }

  public static func listOf(_ items: [RoutineItem], _ routine: String) -> [RoutineItem] {
    items.enumerated().filter { $0.element.routine == routine }
      .sorted { $0.element.position != $1.element.position ? $0.element.position < $1.element.position : $0.offset < $1.offset }
      .map(\.element)
  }

  /// Each item's tick today: its latest log on its list, or nil.
  public static func ticks(_ items: [RoutineItem], _ logs: [RoutineLog], day: String) -> [String: RoutineLog] {
    var out: [String: RoutineLog] = [:]
    for item in items {
      let own = logs.filter { $0.day == day && logOnList($0.routine, item.routine) && logIs($0, item.ref) }
      if let l = latest(own) { out[item.id] = l }
    }
    return out
  }

  /// Supplements on no list at all: the As needed rows.
  public static func asNeeded(_ all: [ItemRef], _ items: [RoutineItem]) -> [ItemRef] {
    all.filter { x in !items.contains { $0.ref.same(x) } }
  }

  public static func asNeededCount(_ logs: [RoutineLog], _ ref: ItemRef, day: String) -> Double {
    logs.filter { $0.day == day && $0.routine == nil && logIs($0, ref) }.reduce(0) { $0 + $1.doses }
  }

  public static func asNeededTick(_ logs: [RoutineLog], _ ref: ItemRef, day: String) -> RoutineLog? {
    latest(logs.filter { $0.day == day && $0.routine == nil && logIs($0, ref) })
  }

  /// The list with an item added at the end (once); positions renumbered.
  public static func withItem(_ list: [RoutineItem], _ routine: String, _ ref: ItemRef, id: String) -> [RoutineItem] {
    let own = listOf(list, routine)
    if own.contains(where: { $0.ref.same(ref) }) { return own }
    return (own + [RoutineItem(id: id, routine: routine, position: own.count, ref: ref)]).enumerated().map { k, i in
      var x = i
      x.position = k
      return x
    }
  }

  /// The list in a dragged order (`ids`, the rows as shown); items not
  /// among them keep their place after. Positions renumbered.
  public static func withOrder(_ list: [RoutineItem], _ routine: String, ids: [String]) -> [RoutineItem] {
    let own = listOf(list, routine)
    let shown = ids.compactMap { id in own.first { $0.id == id } }
    return (shown + own.filter { !ids.contains($0.id) }).enumerated().map { k, i in
      var x = i
      x.position = k
      return x
    }
  }

  public static func withoutItem(_ list: [RoutineItem], _ routine: String, id: String) -> [RoutineItem] {
    listOf(list, routine).filter { $0.id != id }.enumerated().map { k, i in
      var x = i
      x.position = k
      return x
    }
  }

  public static func placements(daily: Bool) -> [Placement] { daily ? [.am, .asNeeded, .none] : Placement.allCases }

  public static func placementLabel(_ p: Placement, daily: Bool) -> String {
    switch p {
    case .am: daily ? "Daily" : "AM"
    case .pm: "PM"
    case .both: "Both"
    case .asNeeded: "As needed"
    case .none: "No list"
    }
  }

  public static func placementOf(_ items: [RoutineItem], _ ref: ItemRef) -> Placement {
    func on(_ r: String) -> Bool { items.contains { $0.routine == r && $0.ref.same(ref) } }
    let am = on("am")
    let pm = on("pm")
    return am && pm ? .both : am ? .am : pm ? .pm : on("none") ? .none : .asNeeded
  }

  /// The lists that change when an item moves to `placement`, each whole.
  public static func placeItem(_ items: [RoutineItem], _ ref: ItemRef, _ placement: Placement, newId: () -> String)
    -> [String: [RoutineItem]]
  {
    var out: [String: [RoutineItem]] = [:]
    for r in lists {
      let want = (placement == .both && r != "none") || placement.rawValue == r
      let own = listOf(items, r)
      let item = own.first { $0.ref.same(ref) }
      if want && item == nil { out[r] = withItem(items, r, ref, id: newId()) }
      if !want, let item { out[r] = withoutItem(items, r, id: item.id) }
    }
    return out
  }

  // MARK: Schedules and skips

  public static func scheduleOf(_ schedules: [Schedule], _ ref: ItemRef) -> Schedule? { schedules.first { $0.ref.same(ref) } }

  /// Due on `day`: day n is due when some k·X rounds down to n. A day that
  /// isn't a day key is not due (it crashed before).
  public static func isDue(_ s: Schedule?, day: String) -> Bool {
    guard let s else { return true }
    guard let d = FoodDay.dayNumber(day), let start = FoodDay.dayNumber(s.startDay) else { return false }
    let n = Double(d - start)
    if n < 0 { return false }
    let eps = 1e-9
    let k = (n / s.everyDays - eps).rounded(.up)
    return k * s.everyDays < n + 1 - eps
  }

  public static func nextDue(_ s: Schedule?, from day: String) -> String? {
    guard let s else { return nil }
    var d = day
    for _ in 0...Int(maxEveryDays + 1) {
      if isDue(s, day: d) { return d }
      d = FoodDay.addDays(d, 1)
    }
    return nil
  }

  public static func isSkipped(_ skips: [RoutineSkip], _ item: RoutineItem, day: String) -> Bool {
    skips.contains { $0.day == day && $0.routine == item.routine && $0.ref.same(item.ref) }
  }

  public struct Today: Sendable, Equatable {
    public let open: [RoutineItem]
    public let skipped: [RoutineItem]
    public let notDue: [RoutineItem]
    public let done: Bool
  }

  /// What a list shows today: open = due, not ticked, not skipped.
  public static func listToday(
    _ items: [RoutineItem], ticks: [String: RoutineLog], skips: [RoutineSkip], schedules: [Schedule], day: String
  ) -> Today {
    let due = items.filter { isDue(scheduleOf(schedules, $0.ref), day: day) }
    let notDue = items.filter { i in !due.contains { $0.id == i.id } }
    let skipped = due.filter { ticks[$0.id] == nil && isSkipped(skips, $0, day: day) }
    let open = due.filter { i in ticks[i.id] == nil && !skipped.contains { $0.id == i.id } }
    return Today(open: open, skipped: skipped, notDue: notDue, done: !due.isEmpty && open.isEmpty)
  }

  public struct ScheduleDay: Sendable, Equatable {
    public let day: String
    public let am: [RoutineItem]
    public let pm: [RoutineItem]
  }

  /// The coming `days` days from `from` (inclusive): each list's due items.
  public static func comingDays(_ items: [RoutineItem], _ schedules: [Schedule], from: String, days: Int) -> [ScheduleDay] {
    (0..<days).map { k in
      let day = FoodDay.addDays(from, k)
      func due(_ r: String) -> [RoutineItem] { listOf(items, r).filter { isDue(scheduleOf(schedules, $0.ref), day: day) } }
      return ScheduleDay(day: day, am: due("am"), pm: due("pm"))
    }
  }

  /// Doses each item needs over those days (Both twice a day), first seen first.
  public static func dosesToPack(_ days: [ScheduleDay]) -> [(ref: ItemRef, doses: Int)] {
    var out: [(ref: ItemRef, doses: Int)] = []
    for d in days {
      for i in d.am + d.pm {
        if let k = out.firstIndex(where: { $0.ref.same(i.ref) }) { out[k].doses += 1 } else { out.append((i.ref, 1)) }
      }
    }
    return out
  }

  /// "Every X days" as typed, kept as typed (1.46 is refused, not 1.5): nil
  /// = not a valid interval.
  public static func everyDays(typed: String) -> Double? {
    guard let x = Format.parseDecimal(typed) else { return nil }
    return x >= minEveryDays && x <= maxEveryDays ? x : nil
  }

  /// The list Today shows now (routineNow), in minutes since midnight; nil = not on Today.
  public static func now(_ nowMs: Double, foodDay: String, amUntil: Double?, pmFrom: Double?) -> String? {
    let date = dateFromMs(nowMs)
    if foodDay != FoodDay.foodDayKey(date) { return pmFrom == nil ? nil : "pm" }
    let min = FoodDay.foodDayMinutes(isoString(ms: nowMs)) ?? 0
    if let pmFrom, min >= pmFrom { return "pm" }
    if let amUntil, min < amUntil { return "am" }
    return nil
  }
}

/// A supplement food typed per dose, stored per 100 g.
public struct DoseLabel: Sendable, Equatable {
  public var weightG: Double
  public var kcal: Double
  public var protein: Double
  public var carbs: Double
  public var fat: Double
  public var micros: [Micro]
  public init(weightG: Double, kcal: Double, protein: Double, carbs: Double, fat: Double, micros: [Micro]) {
    self.weightG = weightG
    self.kcal = kcal
    self.protein = protein
    self.carbs = carbs
    self.fat = fat
    self.micros = micros
  }

  public struct Per100: Sendable, Equatable {
    public let serving: Double
    public let kcal: Double
    public let protein: Double
    public let carbs: Double
    public let fat: Double
    public let micros: [Micro]
  }

  public var per100: Per100 {
    let w = jsRound(weightG * 100) / 100
    let f = w > 0 ? 100 / w : 0
    return Per100(
      serving: w, kcal: kcal * f, protein: protein * f, carbs: carbs * f, fat: fat * f,
      micros: Micros.merge(micros.map { Micro(key: $0.key, name: $0.name, unit: $0.unit, amount: $0.amount * f) }))
  }

  /// The other way, to edit a supplement food per dose.
  public static func of(kcal100: Double, protein100: Double, carbs100: Double, fat100: Double, micros: [Micro], weightG: Double)
    -> DoseLabel
  {
    let f = weightG / 100
    return DoseLabel(
      weightG: weightG, kcal: kcal100 * f, protein: protein100 * f, carbs: carbs100 * f, fat: fat100 * f,
      micros: micros.map { Micro(key: $0.key, name: $0.name, unit: $0.unit, amount: $0.amount * f) })
  }
}
