// The Substances tab's readout (step 5a), from the local database only:
// the latest night out (the last 48 h) resolved from the logs and the
// sleeps as getHealth does, the logs of the last 36 h, the items to tap,
// the Settings → Substances switches and the fitted caffeine half-life.
// Plus the night windows Food and the
// writes use to put a moment on its food day (health.nightWindows), and
// the Library. The reads themselves are in SubstanceReads.swift.
import Foundation
import GRDB
import HealthCore

/// Settings → Substances (profile columns).
public struct SubstanceSettings: Sendable, Equatable {
  public var caffeine = true
  public var nicotine = true
  public var nightOut = true
  public var dailyList = false
  public var alcoholOnSubstances = false
  /// Show Supplements: off hides them on Substances, Today and Insights.
  public var supplements = true
  /// Settings → Substances → Caffeine-free night (batch D).
  public var caffeineFreeLevel: CaffeineLevel = .normal
  /// Settings → Substances → Caffeine half-life (2026-11-11).
  public var halfLifeSource: HalfLifeSource = .nights
  /// Your own number, as typed; kept when another source is picked.
  public var ownHalfLifeH: Double?
  /// Fitted from your nights and kept when Insights is viewed; nil = not yet.
  public var fittedHalfLifeH: Double?

  /// The half-life Specimen uses everywhere (hours).
  public var halfLifeH: Double { halfLifeSource.hours(fittedH: fittedHalfLifeH, ownH: ownHalfLifeH) }

  public init(
    caffeine: Bool = true, nicotine: Bool = true, nightOut: Bool = true, dailyList: Bool = false,
    alcoholOnSubstances: Bool = false, supplements: Bool = true, caffeineFreeLevel: CaffeineLevel = .normal,
    halfLifeSource: HalfLifeSource = .nights, ownHalfLifeH: Double? = nil, fittedHalfLifeH: Double? = nil
  ) {
    self.caffeineFreeLevel = caffeineFreeLevel
    self.halfLifeSource = halfLifeSource
    self.ownHalfLifeH = ownHalfLifeH
    self.fittedHalfLifeH = fittedHalfLifeH
    self.caffeine = caffeine
    self.nicotine = nicotine
    self.nightOut = nightOut
    self.dailyList = dailyList
    self.alcoholOnSubstances = alcoholOnSubstances
    self.supplements = supplements
  }
}

/// A calorie-free item on the intake log.
public struct IntakeProduct: Sendable, Equatable, Identifiable {
  public let id: String
  public let substance: String
  public let name: String
  public let unit: String
  public let defaultDose: Double
  public let content: [Micro]
  public let strength: Double?
  public let strengthUnit: String?
  public let archived: Bool
  public let position: Int
  public let deletedAt: String?
  /// A supplement's switches (2026-11-21): Affects sleep and recovery's
  /// hours (nil = off) and Show in Insights. A nicotine product's Late
  /// within hours are in `affectsSleepHours` too (nil = the default).
  public var affectsSleepHours: Double? = nil
  public var inInsights = true
  /// Under Affects sleep (2026-11-25): the half-life in hours (nil = none)
  /// and the effect (nil = negative, or "positive").
  public var halfLifeHours: Double? = nil
  public var sleepEffect: String? = nil

  /// "6 mg per pouch", "12 puffs", "20 mg/ml, 12 puffs".
  public var strengthText: String {
    let per = unit == Intake.vapeUnit ? "\(Intake.vapeSessionPuffs) puffs" : "per \(unit)"
    guard let strength, let strengthUnit else { return per }
    return strengthUnit == "mg" ? "\(Format.kg(strength)) mg per \(unit)" : "\(Format.kg(strength)) \(strengthUnit), \(per)"
  }

  /// The Library's line.
  public var detail: String {
    guard let strength, let strengthUnit else { return "per \(unit)" }
    return strengthUnit == "mg" ? "\(Format.kg(strength)) mg per \(unit)" : "\(Format.kg(strength)) \(strengthUnit) per \(unit)"
  }
}

/// A logged intake entry (a snapshot of its product).
public struct IntakeEntry: Sendable, Equatable, Identifiable {
  public let id: String
  public let substance: String
  public let productId: String?
  public let name: String
  public let unit: String
  public let dose: Double
  public let content: [Micro]
  public let strength: Double?
  public let strengthUnit: String?
  public let takenAt: String
  public let routine: String?

  public var log: IntakeLog {
    IntakeLog(
      substance: substance, dose: dose, content: content, takenAt: takenAt, name: name, unit: unit, strength: strength,
      strengthUnit: strengthUnit)
  }
}

/// One row of Substances' Tonight / Today list.
public struct SubstanceLogRow: Sendable, Equatable, Identifiable {
  public enum Kind: String, Sendable { case food, intake }
  public let kind: Kind
  public let id: String
  public let at: String
  public let name: String
  public let detail: String
  /// Keeps a night on (not a supplement).
  public let countsForNight: Bool
}

public struct SubstancesHome: Sendable, Equatable {
  public let settings: SubstanceSettings
  /// Fitted from your nights (Phase 15); nil = the 4 h average.
  public let caffeineHalfLifeH: Double?
  /// Drinks and caffeine foods to tap (not archived).
  public let foods: [FoodItem]
  /// Calorie-free items to tap (not archived).
  public let products: [IntakeProduct]
  /// Food logged in the last 36 h, and intake entries.
  public let foodLogs: [LoggedEntry]
  public let intakeLogs: [IntakeEntry]
  /// The latest night (started in the last 48 h), resolved against the
  /// logs and the sleeps known now; nil without one.
  public let night: NightInfo?
  /// Every night out as a food-day window (Food and the writes).
  public let windows: [NightWindow]
  /// Supplements' lists, schedules and skips (step 5b).
  public var routine = RoutineData()
  /// Nights out and marked nights of the last 30 days, newest first (step 5c).
  public var recent: [RecentNight] = []
  /// As needed's status lines by supplementKey (`lateLine`).
  public var lateLines: [String: String] = [:]

  /// The night's end at `now`, or nil while it's on (the 3-hour rule runs
  /// on without a new write).
  public func nightEnd(now: Date) -> NightEnd? {
    guard let night else { return nil }
    return NightsOut.end(night.row, logs: night.logs, sleepOnset: night.sleepOnset, now: epochMs(now))
  }

  public func isOn(now: Date) -> Bool { night != nil && nightEnd(now: now) == nil }

  /// A night that ended without a sleep (3 h without a log, or your End)
  /// can be resumed for 8 h.
  public static let resumeMs = 8 * Stats.hourMs

  public func resumable(now: Date) -> NightEnd? {
    guard let night, let end = nightEnd(now: now), end.source == "auto" || end.source == "tap",
      let at = parseMs(end.at), epochMs(now) - at < Self.resumeMs,
      night.row.endSource != "sleep", night.row.endSource != "manual"
    else { return nil }
    return end
  }

  /// The windows with the latest night as the phone has it now.
  public func windows(now: Date) -> [NightWindow] {
    guard let night else { return windows }
    let w = NightWindow(day: night.row.day, start: parseMs(night.row.startedAt) ?? 0, end: nightEnd(now: now).flatMap { parseMs($0.at) })
    return windows.filter { !($0.day == w.day && $0.start == w.start) } + [w]
  }

  /// The food day a moment belongs to (the night's day while it's on).
  public func dayOf(_ ms: Double, now: Date) -> String { NightsOut.foodDayOf(ms, windows(now: now)) }

  /// The day shown: the night's while it's on, else today's food day.
  public func today(now: Date) -> String {
    if isOn(now: now), let night { return night.row.day }
    return FoodDay.foodDayKey(now)
  }

  /// Where the view's window starts (ms): the night's start, or 04:00 today.
  public func from(now: Date) -> Double {
    if isOn(now: now), let night { return parseMs(night.row.startedAt) ?? 0 }
    return FoodDay.startMs(FoodDay.foodDayKey(now))
  }

  /// Taps of a food in the window.
  public func count(food id: String, from: Double) -> Int {
    foodLogs.filter { e in (e.eatenAt.flatMap(parseMs) ?? -.infinity) >= from && e.items.contains { $0.foodId == id } }.count
  }

  /// Doses of a product in the window (a typed-mg log counts once).
  public func count(product id: String, from: Double) -> Double {
    intakeLogs.filter { ($0.takenAt.isEmpty ? -.infinity : parseMs($0.takenAt) ?? -.infinity) >= from && $0.productId == id }
      .reduce(0) { $0 + ($1.unit == Intake.mgUnit ? 1 : $1.dose) }
  }

  /// Tonight's or today's logs, newest first.
  public func rows(from: Double) -> [SubstanceLogRow] {
    func inWindow(_ iso: String?) -> Bool { iso.flatMap(parseMs).map { $0 >= from } ?? false }
    let food = foodLogs.filter { e in
      inWindow(e.eatenAt)
        && e.items.contains { $0.abv != nil || Exposures.itemCaffeineMg($0.logItem) > 0 || $0.substance == "supplement" }
    }.map { e -> SubstanceLogRow in
      let items = e.items.map(\.logItem)
      let g = Alcohol.itemsAlcoholG(items.map { AlcoholItem(grams: $0.grams, unit: $0.unit, abv: $0.abv, serving: $0.serving) })
      let mg = items.reduce(0) { $0 + Exposures.itemCaffeineMg($1) }
      let ml = e.items.reduce(0) { $0 + ($1.unit == "ml" ? $1.grams : 0) }
      let kcal = e.items.reduce(0) { $0 + $1.per100.kcal * $1.grams / 100 }
      let supplement = Intake.isSupplementEntry(e.items.map(\.substance))
      let detail = [
        supplement ? "\(Format.metric(kcal)) kcal" : nil,
        ml > 0 ? "\(Format.metric(ml)) ml" : nil,
        g > 0 ? "\(Format.num(g, 1)) g alcohol" : nil,
        mg > 0 ? "\(Format.metric(mg)) mg caffeine" : nil,
        e.routine.map(Self.routineLabel),
      ].compactMap { $0 }.joined(separator: ", ")
      return SubstanceLogRow(
        kind: .food, id: e.id, at: e.eatenAt!, name: e.name, detail: detail, countsForNight: !supplement)
    }
    let intake = intakeLogs.filter { inWindow($0.takenAt) }.map { e -> SubstanceLogRow in
      let mg = Intake.amount(e.log, e.substance)
      let detail: String
      if e.substance == "supplement" {
        detail = [Format.doseText(dose: e.dose, strength: e.strength, strengthUnit: e.strengthUnit), e.routine.map(Self.routineLabel)]
          .compactMap { $0 }.joined(separator: ", ")
      } else if e.unit == Intake.mgUnit {
        detail = "\(Format.metric(e.dose)) mg"
      } else {
        detail = Intake.countDetail(dose: e.dose, unit: e.unit, mg: mg)
      }
      return SubstanceLogRow(
        kind: .intake, id: e.id, at: e.takenAt, name: e.name, detail: detail, countsForNight: e.substance != "supplement")
    }
    return (food + intake).enumerated().sorted { a, b in
      let (x, y) = (parseMs(a.1.at) ?? 0, parseMs(b.1.at) ?? 0)
      return x != y ? x > y : a.0 < b.0
    }.map(\.1)
  }

  /// The label a log gets from a routine.
  static func routineLabel(_ r: String) -> String {
    switch r {
    case "am": return "AM"
    case "pm": return "PM"
    case "daily": return "Daily"
    default: return r
    }
  }
}

extension LoggedItem {
  var logItem: FoodLog.Item {
    FoodLog.Item(grams: grams, unit: unit, abv: abv, serving: serving, micros: micros100, foodId: foodId, name: name, substance: substance)
  }
}

extension LoggedEntry {
  public var foodLog: FoodLog { FoodLog(day: day, eatenAt: eatenAt, items: items.map(\.logItem)) }
}

/// Everything in the Substances library, hidden and deleted items too.
public struct SubstanceLibrary: Sendable, Equatable {
  public let foods: [FoodItem]
  public let products: [IntakeProduct]
  /// When each deleted item was deleted, by id.
  public let deletedAt: [String: String]
  public let settings: SubstanceSettings
  /// Which list each supplement is on.
  public var routine = RoutineData()
}
