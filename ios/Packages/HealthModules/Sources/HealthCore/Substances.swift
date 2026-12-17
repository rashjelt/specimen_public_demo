// Step 5a's logic: what you had from both logs (exposure: alcohol and
// caffeine from logged labels, caffeine and nicotine from the intake log),
// the caffeine still in the body and when it's mostly cleared
// (CaffeineClearance.swift), an intake item's content per
// unit and the caffeine tap's time, drink labels and nights as food-day
// windows (foodDayOf, nightWindows, nightBoundary, instantAtClock).
// Checked by SubstanceFixtureTests.
import Foundation

// MARK: - Alcohol (the rest of it; Readiness.swift has the item sums)

extension Alcohol {
  /// One Finnish standard drink (alkoholiannos): 12 g of alcohol.
  public static let standardDrinkG = 12.0  // science: decisions.md 2026-11-22

  public static func standardDrinks(_ grams: Double) -> Double { grams / standardDrinkG }

  /// kcal per 100 ml from the label: alcohol at 7 kcal/g plus carbs,
  /// protein and fat, one decimal.
  public static func drinkKcal100(abv: Double, carbs: Double, protein: Double = 0, fat: Double = 0) -> Double {
    let e = Nutrition.energyFactors
    let kcal = Nutrition.alcoholKcalPerG * grams(ml: 100, abv: abv) + e.carbs * carbs + e.protein * protein + e.fat * fat
    return jsRound(kcal * 10) / 10
  }
}

// MARK: - Logs as the analyses see them

/// A logged food entry, as far as alcohol and caffeine go.
public struct FoodLog: Sendable, Equatable {
  public struct Item: Sendable, Equatable {
    public let grams: Double
    public let unit: String
    public let abv: Double?
    public let serving: Double?
    public let micros: [Micro]
    public let foodId: String?
    public let name: String
    public let substance: String?
    public init(
      grams: Double, unit: String, abv: Double?, serving: Double?, micros: [Micro], foodId: String? = nil, name: String = "",
      substance: String? = nil
    ) {
      self.grams = grams
      self.unit = unit
      self.abv = abv
      self.serving = serving
      self.micros = micros
      self.foodId = foodId
      self.name = name
      self.substance = substance
    }
    var alcohol: AlcoholItem { AlcoholItem(grams: grams, unit: unit, abv: abv, serving: serving) }
  }

  /// Food day.
  public let day: String
  /// When it was eaten; nil when logged afterwards.
  public let eatenAt: String?
  public let items: [Item]
  public init(day: String, eatenAt: String?, items: [Item]) {
    self.day = day
    self.eatenAt = eatenAt
    self.items = items
  }
}

/// A calorie-free intake entry.
public struct IntakeLog: Sendable, Equatable {
  public let substance: String
  public let dose: Double
  /// Amount per unit (caffeine and nicotine in mg).
  public let content: [Micro]
  public let takenAt: String
  public let name: String?
  public let unit: String?
  /// One dose's strength as logged (a supplement's "Also taken").
  public let strength: Double?
  public let strengthUnit: String?
  public init(
    substance: String, dose: Double, content: [Micro], takenAt: String, name: String? = nil, unit: String? = nil,
    strength: Double? = nil, strengthUnit: String? = nil
  ) {
    self.substance = substance
    self.dose = dose
    self.content = content
    self.takenAt = takenAt
    self.name = name
    self.unit = unit
    self.strength = strength
    self.strengthUnit = strengthUnit
  }
}

// MARK: - Intake

public enum Intake {
  public static let mgUnit = "mg"
  public static let doseUnit = "dose"
  public static let vapeUnit = "session"
  /// One vape session = 12 puffs, the puffs of one cigarette (11–15, Higgins
  /// 2016): the user's call 2026-12-15, as no one takes 30 in a session. By
  /// nicotine it is about a third of a cigarette (Farsalinos 2014). Past taps
  /// keep counting as one unit each.
  public static let vapeSessionPuffs = 12  // science: decisions.md 2026-12-15
  /// A caffeine tap is stamped this long after it (you tap, then drink).
  public static let caffeineDelayMin = 30.0  // science: decisions.md 2026-11-22
  public static let strengthUnits = ["mg", "mg/ml", "%", "µg", "g"]
  public static let supplementUnits = ["mg", "µg", "g"]

  /// dose × the content per unit; nil when the product doesn't say.
  public static func amount(_ e: IntakeLog, _ key: String) -> Double? {
    Micros.amount(e.content, key).map { $0 * e.dose }
  }

  /// Content per unit from a product's strength (contentFromStrength).
  public static func contentFromStrength(
    substance: String, unit: String, strength: Double?, strengthUnit: String?, name: String = ""
  ) -> [Micro] {
    if substance == "supplement" { return supplementContent(name: name, strength: strength, unit: strengthUnit) }
    let mg: Double? = unit == mgUnit ? 1 : strengthUnit == "mg" ? strength : nil
    guard let mg, mg >= 0 else { return [] }
    return Micros.make(substance, mg, "mg").map { [$0] } ?? []
  }

  /// Every run of consecutive words, longest first.
  static func windows(_ words: [String]) -> [String] {
    var out: [String] = []
    var len = words.count
    while len >= 1 {
      var i = 0
      while i + len <= words.count {
        out.append(words[i..<(i + len)].joined(separator: " "))
        i += 1
      }
      len -= 1
    }
    return out
  }

  /// The catalogue nutrient a supplement is named after (nutrientForName).
  public static func nutrientForName(_ name: String) -> MicroDef? {
    func isNutrient(_ d: MicroDef?) -> MicroDef? {
      guard let d, d.key != "nicotine", d.key != "caffeine" else { return nil }
      return d
    }
    if let whole = isNutrient(Micros.findDef(name)) { return whole }
    let cleaned = name.replacing(/\(.*?\)/, with: " ").replacing(/[,;\/+&]/, with: " ")
    let words = cleaned.split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { !$0.isEmpty }
    for w in windows(words) {
      if w.count < 3 && w.firstMatch(of: /\d/) == nil { continue }
      if let def = isNutrient(Micros.findDef(w)) { return def }
    }
    return nil
  }

  /// What one dose of a supplement counts toward the micronutrients.
  public static func supplementContent(name: String, strength: Double?, unit: String?, label: [Micro] = []) -> [Micro] {
    if !label.isEmpty { return Micros.merge(label) }
    guard let strength, let unit, strength >= 0, let def = nutrientForName(name) else { return [] }
    return Micros.make(def.name, strength, unit).map { [$0] } ?? []
  }

  /// A calorie-free caffeine item's content per unit: its caffeine plus
  /// the nutrients pasted from its label.
  public static func caffeineContent(unit: String, strength: Double?, strengthUnit: String?, label: [Micro] = []) -> [Micro] {
    contentFromStrength(substance: "caffeine", unit: unit, strength: strength, strengthUnit: strengthUnit)
      + label.filter { $0.key != "caffeine" && $0.key != "nicotine" }
  }

  /// When a caffeine tap counts as had: the tap + 30 min, unless that
  /// crosses into the next food day.
  public static func caffeineLogTime(tapMs: Double, dayOf: (Double) -> String) -> Double {
    let t = tapMs + caffeineDelayMin * 60_000
    return dayOf(t) == dayOf(tapMs) ? t : tapMs
  }

  /// Intake that keeps a night out on (supplements don't).
  public static func countsForNight(_ substance: String) -> Bool { substance == "caffeine" || substance == "nicotine" }

  /// Every item is a supplement food: a supplement, not food, for nights.
  public static func isSupplementEntry(_ substances: [String?]) -> Bool {
    !substances.isEmpty && substances.allSatisfy { $0 == "supplement" }
  }
}

// MARK: - Exposure

public struct AlcoholSummary: Sendable, Equatable {
  public let grams: Double
  public let standardDrinks: Double
  /// Servings with alcohol (itemDrinks).
  public let drinks: Double
  public let firstAt: String?
  public let lastAt: String?
}

public struct CaffeineSummary: Sendable, Equatable {
  public let mg: Double
  public let fromFood: Double
  public let fromIntake: Double
}

public struct NicotineSummary: Sendable {
  public let units: Double
  public let byUnit: [Format.UnitCount]
  /// Total mg, only when every entry's product says its mg per unit.
  public let mg: Double?
  public let lastAt: String?
}

public struct DaySubstances: Sendable, Equatable {
  public var alcoholG: Double
  public var caffeineMg: Double
  public var nicotineUnits: Double
  /// `nicotineUnits` by product and unit, in the order first logged (Last
  /// week review's "12 pouches + 8 cigarettes", 2026-11-24).
  public var nicotineByUnit: [Format.UnitCount] = []
}

public enum Exposures {
  /// Caffeine (mg) in a logged item: the label's mg per 100 × amount.
  public static func itemCaffeineMg(_ i: FoodLog.Item) -> Double {
    Micros.amount(i.micros, "caffeine").map { $0 * i.grams / 100 } ?? 0
  }

  static func inWindow(_ iso: String?, _ from: Double, _ to: Double) -> Bool {
    guard let iso, let t = parseMs(iso) else { return false }
    return t >= from && t < to
  }

  /// Alcohol logged in [from, to) by the time it was had.
  public static func alcoholIn(_ foods: [FoodLog], from: Double, to: Double) -> AlcoholSummary {
    var grams = 0.0
    var drinks = 0.0
    var first: String?
    var last: String?
    for f in foods where inWindow(f.eatenAt, from, to) {
      let items = f.items.map(\.alcohol)
      let g = Alcohol.itemsAlcoholG(items)
      if g <= 0 { continue }
      grams += g
      drinks += Alcohol.itemsDrinks(items)
      let t = parseMs(f.eatenAt!)!
      if first == nil || t < parseMs(first!)! { first = f.eatenAt }
      if last == nil || t > parseMs(last!)! { last = f.eatenAt }
    }
    return AlcoholSummary(
      grams: grams, standardDrinks: Alcohol.standardDrinks(grams), drinks: drinks, firstAt: first, lastAt: last)
  }

  /// Caffeine had in [from, to): labels of logged food + intake entries.
  public static func caffeineIn(_ foods: [FoodLog], _ intake: [IntakeLog], from: Double, to: Double) -> CaffeineSummary {
    var fromFood = 0.0
    for f in foods where inWindow(f.eatenAt, from, to) { for i in f.items { fromFood += itemCaffeineMg(i) } }
    var fromIntake = 0.0
    for e in intake where e.substance == "caffeine" && inWindow(e.takenAt, from, to) {
      fromIntake += Intake.amount(e, "caffeine") ?? 0
    }
    return CaffeineSummary(mg: fromFood + fromIntake, fromFood: fromFood, fromIntake: fromIntake)
  }

  /// "name\0unit" counts as rows, most first (stable on ties, as JS's sort).
  static func countsByUnit(_ keys: [String], _ counts: [String: Double]) -> [Format.UnitCount] {
    keys.enumerated().map { i, k -> (Int, Format.UnitCount) in
      let parts = k.components(separatedBy: "\u{0}")
      return (i, Format.UnitCount(name: parts[0], unit: parts.count > 1 ? parts[1] : "", count: counts[k] ?? 0))
    }
    .sorted { a, b in a.1.count != b.1.count ? a.1.count > b.1.count : a.0 < b.0 }
    .map(\.1)
  }

  public static func nicotineIn(_ intake: [IntakeLog], from: Double, to: Double) -> NicotineSummary {
    let t = nicotineTotals(intake.lazy.filter { inWindow($0.takenAt, from, to) })
    return NicotineSummary(units: t.units, byUnit: t.byUnit, mg: t.units > 0 ? t.mg : nil, lastAt: t.lastAt)
  }

  struct NicotineTotals {
    var units = 0.0
    var byUnit: [Format.UnitCount] = []
    /// Nil when any entry's product doesn't say its mg per unit.
    var mg: Double? = 0
    /// The latest time (ms) and its text as logged (the first of equal times).
    var lastMs: Double?
    var lastAt: String?
  }

  /// Nicotine units, by product and unit, mg and the latest time, for
  /// Substances' window and a night's summary. An entry whose time can't be
  /// read is skipped.
  static func nicotineTotals(_ intake: some Sequence<IntakeLog>) -> NicotineTotals {
    var out = NicotineTotals()
    var keys: [String] = []
    var perUnit: [String: Double] = [:]
    for e in intake where e.substance == "nicotine" {
      guard let at = parseMs(e.takenAt) else { continue }
      out.units += e.dose
      let k = "\(e.name ?? "")\u{0}\(e.unit ?? "unit")"
      if perUnit[k] == nil { keys.append(k) }
      perUnit[k, default: 0] += e.dose
      let a = Intake.amount(e, "nicotine")
      out.mg = a == nil || out.mg == nil ? nil : out.mg! + a!
      if out.lastMs.map({ at > $0 }) ?? true { (out.lastMs, out.lastAt) = (at, e.takenAt) }
    }
    out.byUnit = countsByUnit(keys, perUnit)
    return out
  }

  /// Totals per food day: food entries by their day, intake entries by
  /// the food day they fall on (`dayOf`, which knows about nights out).
  public static func substancesByDay(_ foods: [FoodLog], _ intake: [IntakeLog], dayOf: (String) -> String)
    -> [String: DaySubstances]
  {
    var out: [String: DaySubstances] = [:]
    for f in foods {
      for i in f.items {
        let g = Alcohol.itemAlcoholG(i.alcohol)
        let c = itemCaffeineMg(i)
        if g > 0 { out[f.day, default: .init(alcoholG: 0, caffeineMg: 0, nicotineUnits: 0)].alcoholG += g }
        if c > 0 { out[f.day, default: .init(alcoholG: 0, caffeineMg: 0, nicotineUnits: 0)].caffeineMg += c }
      }
    }
    for e in intake {
      let day = dayOf(e.takenAt)
      if e.substance == "caffeine" {
        let c = Intake.amount(e, "caffeine") ?? 0
        if c > 0 { out[day, default: .init(alcoholG: 0, caffeineMg: 0, nicotineUnits: 0)].caffeineMg += c }
      } else if e.substance == "nicotine" {
        out[day, default: .init(alcoholG: 0, caffeineMg: 0, nicotineUnits: 0)].nicotineUnits += e.dose
        // Keyed as nicotineIn's rows: product name and unit.
        Format.UnitCount.add(
          Format.UnitCount(name: e.name ?? "", unit: e.unit ?? "unit", count: e.dose), to: &out[day]!.nicotineByUnit)
      }
    }
    return out
  }
}

// MARK: - Nights as food-day windows

/// A night as a time window: its day holds everything from start until
/// end (nil = still on).
public struct NightWindow: Sendable, Equatable {
  public let day: String
  public let start: Double
  public let end: Double?
  public init(day: String, start: Double, end: Double?) {
    self.day = day
    self.start = start
    self.end = end
  }
}

extension NightsOut {
  /// 04:00 local on the day after the night (ms).
  public static func boundary(_ day: String) -> Double { FoodDay.startMs(FoodDay.addDays(day, 1)) }

  /// The food day an instant belongs to: a night's day while the night is
  /// on, else the 04:00 rule.
  public static func foodDayOf(_ ms: Double, _ nights: [NightWindow]) -> String {
    for w in nights {
      let end = w.end ?? w.start + openNightMaxMs
      if ms >= w.start && ms < end { return w.day }
    }
    return FoodDay.foodDayKey(dateFromMs(ms))
  }

  public static func foodDayOf(_ iso: String, _ nights: [NightWindow]) -> String {
    foodDayOf(parseMs(iso) ?? 0, nights)
  }

  /// Nights as day windows (an open night runs until now).
  public static func windows(_ nights: [NightInfo]) -> [NightWindow] {
    nights.map { NightWindow(day: $0.row.day, start: parseMs($0.row.startedAt) ?? 0, end: $0.end.flatMap { parseMs($0.at) }) }
  }

  /// "HH:MM" (local) as the latest such moment at or before `now`.
  public static func instantAtClock(_ hhmm: String, now: Double) -> Double? {
    guard let m = hhmm.wholeMatch(of: /(\d{1,2}):(\d{2})/), let h = Int(m.1), let mi = Int(m.2) else { return nil }
    guard h < 24, mi < 60 else { return nil }
    let today = FoodDay.dayKey(dateFromMs(now))
    let t = FoodDay.zonedToUtcMs(today, h, mi)
    // Yesterday's date, not 24 h back: across a clock change a day is 23 or 25 h.
    return t > now + 60_000 ? FoodDay.zonedToUtcMs(FoodDay.addDays(today, -1), h, mi) : t
  }
}
