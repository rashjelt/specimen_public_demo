// Step 5c's logic (the estimated blood alcohol at sleep onset: Bac.swift):
// one unit per sleep with its waking day and the night out it ended
// (sleepUnits, unitLogs), what you had before it (nightInputs: alcohol,
// nicotine, caffeine and the supplements taken), recentNights and
// morningUnit, fed by HealthData. What followed against your own normal and
// the page (nightSummary): NightOutcomes.swift. Checked by NightFixtureTests.
import Foundation

// MARK: - Sleep units

/// One sleep, the waking day before it and the night out it ended.
public struct SleepUnit: Sendable, Equatable {
  /// The evening's food day: the summary page's day.
  public let day: String
  /// The sleep; nil while waiting for it, or when you didn't sleep.
  public let sleep: Night?
  /// Nights out that ended with this sleep, oldest first.
  public let nightsOut: [NightInfo]
  /// Sleep onset for the analysis (ms).
  public let onset: Double?
  /// The waking day: logs in [from, to) are this sleep's (from may be -∞).
  public let from: Double
  public let to: Double
  public let noSleep: Bool
  public let waiting: Bool
}

public struct AlcoholInputs: Sendable, Equatable {
  public let grams: Double
  public let drinks: Double
  public let standardDrinks: Double
  public let avgAbv: Double
  public let spiritsShare: Double
  public let start: String
  public let lastAt: String
  public let durationMin: Double
  public let paceGPerHour: Double
  public let lastToSleepMin: Double?
  public let bac: Double?
  /// Alcohol during sleep (AlcoholSleep.swift); nil when unknown.
  public var sleep: SleepAlcohol? = nil
}

public struct NicotineInputs: Sendable, Equatable {
  public let units: Double
  public let byUnit: [Format.UnitCount]
  public let mg: Double?
  public let lastAt: String
  public let lastToSleepMin: Double?
}

public struct CaffeineInputs: Sendable, Equatable {
  public let mg: Double
  public let after15Mg: Double
  public let leftAtOnsetMg: Double?
  public let doses: [CaffeineDose]
  /// The half-life `leftAtOnsetMg` used (Settings → Substances).
  public var halfLifeH = CaffeineClearance.halfLifeHours
  /// A dose big enough, close enough to sleep, to make the night late
  /// (`CaffeineBigDose`); nil without one.
  public var bigDose: CaffeineDose? = nil
}

/// A supplement or medicine taken in the waking day ("Also taken").
public struct TakenSupplement: Sendable, Equatable {
  public let key: String
  public let name: String
  public let doses: Double
  public let strength: (amount: Double, unit: String)?
  public let lastAt: String
  public let lastToSleepMin: Double?

  public static func == (a: Self, b: Self) -> Bool {
    a.key == b.key && a.name == b.name && a.doses == b.doses && a.strength?.amount == b.strength?.amount
      && a.strength?.unit == b.strength?.unit && a.lastAt == b.lastAt && a.lastToSleepMin == b.lastToSleepMin
  }
}

public struct NightInputs: Sendable, Equatable {
  public let alcohol: AlcoholInputs?
  public let nicotine: NicotineInputs?
  public let caffeine: CaffeineInputs?
  public let items: [TakenSupplement]
}

extension Format.UnitCount: Equatable {
  public static func == (a: Self, b: Self) -> Bool { a.name == b.name && a.unit == b.unit && a.count == b.count }
}

public enum NightSummaries {
  /// How far back before a sleep its logs reach (method).
  public static let wakingHours = 24.0  // science: decisions.md 2026-12-06
  /// Spirits: above 22 % vol (the Finnish Alcohol Act's strong drinks).
  public static let spiritsAbv = 22.0  // science: decisions.md 2026-12-06
  /// The shortest drinking time a pace is divided by (method).
  public static let minPaceHours = 1.0  // science: decisions.md 2026-12-06
  /// Caffeine from this local time on counts as late.
  public static let lateCaffeine = (h: 15, m: 0)  // science: decisions.md 2026-11-22

  /// supplementKey: its name, case and spacing ignored.
  public static func supplementKey(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacing(/\s+/, with: " ")
      .lowercased(with: Locale(identifier: "fi_FI"))
  }

  /// Every sleep with an onset, and each ended night out without one, by evening day.
  public static func sleepUnits(_ nights: [Night], _ nightsOut: [NightInfo]) -> [SleepUnit] {
    // Each onset parsed once, not in every comparison and lookup.
    let ordered = nights.enumerated().filter { $0.element.onset != nil }
      .map { (night: $0.element, offset: $0.offset, parsed: parseMs($0.element.onset!)) }
      .sorted { a, b in
        let x = a.parsed ?? 0
        let y = b.parsed ?? 0
        return x != y ? x < y : a.offset < b.offset
      }
    let sleeps = ordered.map(\.night)
    let onsets = ordered.map(\.parsed)
    let rings = onsets.map { $0 ?? 0 }
    let ended = Marks.endedBy(nightsOut, onsets: onsets)
    let used = Set(ended.values.joined().map(\.row.id))
    var out: [SleepUnit] = []
    var prev = -Double.infinity
    for (i, s) in sleeps.enumerated() {
      let ring = rings[i]
      let outs = ended[i] ?? []
      out.append(
        SleepUnit(
          day: outs.first?.row.day ?? FoodDay.addDays(s.day, -1), sleep: s, nightsOut: outs,
          onset: Marks.analysisOnset(s, outs), from: max(prev, ring - wakingHours * Stats.hourMs), to: ring, noSleep: false,
          waiting: false))
      prev = ring
    }
    for n in nightsOut {
      guard !used.contains(n.row.id), let e = n.end, let end = parseMs(e.at) else { continue }
      let started = parseMs(n.row.startedAt) ?? 0
      let before = rings.lastIndex { $0 < started }
      let asleep: Double? = e.source == "sleep" && !n.row.noSleep ? end : nil
      out.append(
        SleepUnit(
          day: n.row.day, sleep: nil, nightsOut: [n], onset: asleep,
          from: max(before.flatMap { onsets[$0] } ?? -.infinity, end - wakingHours * Stats.hourMs), to: end,
          noSleep: n.row.noSleep, waiting: !n.row.noSleep && asleep == nil))
    }
    return out.enumerated().sorted { a, b in
      if a.element.day != b.element.day { return a.element.day < b.element.day }
      if a.element.to != b.element.to { return a.element.to < b.element.to }
      return a.offset < b.offset
    }.map(\.element)
  }

  /// The unit for an evening's food day: a night out first, then a sleep.
  public static func unitForDay(_ units: [SleepUnit], _ day: String) -> SleepUnit? {
    let list = units.filter { $0.day == day }
    return list.first { !$0.nightsOut.isEmpty } ?? list.first { $0.sleep != nil }
  }

  /// This unit's logs: its waking day, minus other nights out, plus its own.
  public static func unitLogs<F, I>(
    _ unit: SleepUnit, _ allNightsOut: [NightInfo], foods: [F], eatenAt: (F) -> String?, intake: [I],
    takenAt: (I) -> String
  ) -> (foods: [F], intake: [I]) {
    unitLogs(unit, OutWindows(allNightsOut), foods: foods, eatenAt: eatenAt, intake: intake, takenAt: takenAt)
  }

  /// Each night out's window (start, end or open), parsed once for many units.
  public struct OutWindows: Sendable {
    let all: [(id: String, start: Double, end: Double)]
    public init(_ nightsOut: [NightInfo]) {
      all = nightsOut.map { ($0.row.id, parseMs($0.row.startedAt) ?? 0, $0.end.flatMap { parseMs($0.at) } ?? .infinity) }
    }
  }

  public static func unitLogs<F, I>(
    _ unit: SleepUnit, _ windows: OutWindows, foods: [F], eatenAt: (F) -> String?, intake: [I], takenAt: (I) -> String
  ) -> (foods: [F], intake: [I]) {
    func inAny(_ t: Double, _ ws: [(Double, Double)]) -> Bool { ws.contains { t >= $0.0 && t <= $0.1 } }
    let own = OutWindows(unit.nightsOut).all.map { ($0.start, $0.end) }
    let ids = Set(unit.nightsOut.map(\.row.id))
    // Only windows that reach into the unit's span can hold one of its logs
    // (the check below needs from ≤ t < to), so the rest of the year's are skipped.
    let other = windows.all.filter { !ids.contains($0.id) && $0.start < unit.to && $0.end >= unit.from }.map { ($0.start, $0.end) }
    func mine(_ iso: String?) -> Bool {
      guard let iso, let t = parseMs(iso) else { return false }
      return inAny(t, own) || (t >= unit.from && t < unit.to && !inAny(t, other))
    }
    return (foods.filter { mine(eatenAt($0)) }, intake.filter { mine(takenAt($0)) })
  }

  public static func unitLogs(_ unit: SleepUnit, _ allNightsOut: [NightInfo], foods: [FoodLog], intake: [IntakeLog])
    -> (foods: [FoodLog], intake: [IntakeLog])
  {
    unitLogs(unit, allNightsOut, foods: foods, eatenAt: \.eatenAt, intake: intake, takenAt: \.takenAt)
  }

  public static func unitLogs(_ unit: SleepUnit, _ windows: OutWindows, foods: [FoodLog], intake: [IntakeLog])
    -> (foods: [FoodLog], intake: [IntakeLog])
  {
    unitLogs(unit, windows, foods: foods, eatenAt: \.eatenAt, intake: intake, takenAt: \.takenAt)
  }

  static func minutesBetween(_ from: Double, _ to: Double) -> Double { max(0, (to - from) / Stats.minuteMs) }

  /// One dose count for a supplement food: amount ÷ its dose weight, at least 1.
  public static func foodDoses(grams: Double, foodId: String?, servings: [String: Double]) -> Double {
    if let id = foodId, let w = servings[id], w != 0 { return max(1, jsRound(grams / w)) }
    return 1
  }

  /// Supplements and medicines in a unit's logs, one row per supplement.
  public static func supplementsTaken(
    _ foods: [FoodLog], _ intake: [IntakeLog], onset: Double?, servings: [String: Double] = [:]
  ) -> [TakenSupplement] {
    var keys: [String] = []
    var by: [String: TakenSupplement] = [:]
    func add(_ name: String, _ at: String, _ doses: Double, _ strength: (amount: Double, unit: String)?) {
      let key = supplementKey(name)
      let t = parseMs(at) ?? 0
      let prev = by[key]
      let latest = prev == nil || t >= (parseMs(prev!.lastAt) ?? 0)
      if prev == nil { keys.append(key) }
      by[key] = TakenSupplement(
        key: key, name: latest ? name : prev!.name, doses: (prev?.doses ?? 0) + doses,
        strength: latest ? strength : prev!.strength, lastAt: latest ? at : prev!.lastAt, lastToSleepMin: nil)
    }
    for e in intake where e.substance == "supplement" {
      guard let name = e.name, !name.isEmpty else { continue }
      let strength: (amount: Double, unit: String)? =
        if let s = e.strength, let u = e.strengthUnit, !u.isEmpty { (s, u) } else { nil }
      add(name, e.takenAt, e.dose, strength)
    }
    for f in foods {
      guard let at = f.eatenAt else { continue }
      for i in f.items where i.substance == "supplement" && !i.name.isEmpty {
        add(i.name, at, foodDoses(grams: i.grams, foodId: i.foodId, servings: servings), nil)
      }
    }
    return keys.enumerated().map { k, key -> (Int, TakenSupplement) in
      let x = by[key]!
      return (
        k,
        TakenSupplement(
          key: x.key, name: x.name, doses: x.doses, strength: x.strength, lastAt: x.lastAt,
          lastToSleepMin: onset.map { minutesBetween(parseMs(x.lastAt) ?? 0, $0) })
      )
    }
    .sorted { a, b in
      let x = parseMs(a.1.lastAt) ?? 0
      let y = parseMs(b.1.lastAt) ?? 0
      return x != y ? x < y : a.0 < b.0
    }.map(\.1)
  }

  /// What you had before a sleep (or during a night out without one).
  public static func nightInputs(
    unit: SleepUnit, foods: [FoodLog], intake: [IntakeLog], allFoods: [FoodLog], allIntake: [IntakeLog], body: Bac.Body?,
    servings: [String: Double] = [:], timeZone: TimeZone = FoodDay.timeZone,
    halfLifeH: Double = CaffeineClearance.halfLifeHours
  ) -> NightInputs {
    let onset = unit.onset

    var grams = 0.0
    var drinks = 0.0
    var ml = 0.0
    var abvMl = 0.0
    var spiritsG = 0.0
    var first = Double.infinity
    var last = -Double.infinity
    var bacDrinks: [Bac.Drink] = []
    for f in foods {
      guard let at = f.eatenAt, let t = parseMs(at) else { continue }
      for i in f.items {
        let g = Alcohol.itemAlcoholG(i.alcohol)
        if g <= 0 { continue }
        grams += g
        drinks += Alcohol.itemDrinks(i.alcohol)
        ml += Alcohol.itemMl(i.alcohol)
        abvMl += Alcohol.itemMl(i.alcohol) * i.abv!
        if i.abv! > spiritsAbv { spiritsG += g }
        first = min(first, t)
        last = max(last, t)
        bacDrinks.append(Bac.Drink(at: t, grams: g))
      }
    }
    var alcohol: AlcoholInputs?
    if drinks > 0 {
      let nightStart = unit.nightsOut.first.flatMap { parseMs($0.row.startedAt) } ?? .infinity
      let start = min(first, nightStart)
      let durationMin = minutesBetween(start, last)
      alcohol = AlcoholInputs(
        grams: grams, drinks: drinks, standardDrinks: Alcohol.standardDrinks(grams), avgAbv: abvMl / ml,
        spiritsShare: spiritsG / grams, start: isoString(ms: start), lastAt: isoString(ms: last), durationMin: durationMin,
        paceGPerHour: grams / max(minPaceHours, durationMin / 60),
        lastToSleepMin: onset.map { minutesBetween(last, $0) },
        bac: onset.flatMap { o in body.flatMap { Bac.at(bacDrinks, o, body: $0) } },
        sleep: AlcoholSleep.inputs(bacDrinks, window: AlcoholSleep.window(onset: onset, sleep: unit.sleep), body: body))
    }

    let nic = Exposures.nicotineTotals(intake)
    let nicotine: NicotineInputs? = nic.lastMs.flatMap { lastNic in
      nic.units > 0
        ? NicotineInputs(
          units: nic.units, byUnit: nic.byUnit, mg: nic.mg, lastAt: isoString(ms: lastNic),
          lastToSleepMin: onset.map { minutesBetween(lastNic, $0) })
        : nil
    }

    let late = FoodDay.zonedToUtcMs(unit.day, lateCaffeine.h, lateCaffeine.m, timeZone: timeZone)
    var caffeineMg = 0.0
    var after15 = 0.0
    func addCaffeine(_ at: String, _ amount: Double) {
      caffeineMg += amount
      if (parseMs(at) ?? 0) >= late { after15 += amount }
    }
    for f in foods { if let at = f.eatenAt { for i in f.items { addCaffeine(at, Exposures.itemCaffeineMg(i)) } } }
    for e in intake where e.substance == "caffeine" { addCaffeine(e.takenAt, Intake.amount(e, "caffeine") ?? 0) }
    let doses = onset.map { CaffeineClearance.doses(allFoods, allIntake, onset: $0) } ?? []
    let left = onset == nil ? nil : CaffeineClearance.leftOf(doses, halfLifeH: halfLifeH)
    let caffeine: CaffeineInputs? =
      caffeineMg > 0 || (left ?? 0) > 0
      ? CaffeineInputs(
        mg: caffeineMg, after15Mg: after15, leftAtOnsetMg: left, doses: doses, halfLifeH: halfLifeH, bigDose: CaffeineBigDose.of(doses))
      : nil

    return NightInputs(
      alcohol: alcohol, nicotine: nicotine, caffeine: caffeine,
      items: supplementsTaken(foods, intake, onset: onset, servings: servings))
  }

  /// The evening and the day after a night left out of the normals or a night out.
  public static func unusualDays(_ units: [SleepUnit]) -> Set<String> {
    var out = Set<String>()
    for u in units where u.sleep.map({ !NightOutcomes.inNormal($0) }) == true || !u.nightsOut.isEmpty {
      out.insert(u.day)
      out.insert(u.sleep?.day ?? FoodDay.addDays(u.day, 1))
    }
    return out
  }

  /// The night Today's card is about.
  public static func morningUnit(_ units: [SleepUnit], today: String, foodToday: String) -> SleepUnit? {
    let unit =
      units.first { $0.sleep?.day == today }
      ?? units.filter { $0.sleep == nil && $0.day < foodToday && $0.day >= FoodDay.addDays(foodToday, -1) }.last
    guard let unit, NightReasons.shows(unit) else { return nil }
    return unit
  }

  /// Recent nights out and nights the card would show, newest first (recentNights).
  public static func recent(_ units: [SleepUnit], fromDay: String) -> [SleepUnit] {
    var seen = Set<String>()
    return Array(
      units.filter { $0.day >= fromDay && NightReasons.shows($0) }
        .filter { seen.insert($0.day).inserted }
        .reversed())
  }

  /// The Recent nights row's line: "Night out, 5 drinks, nicotine 2, caffeine, Stimulant, Melatonin".
  /// `drinks` is the night's whole count, the night summary's own number
  /// (decisions.md 2026-12-15: the mark's count stops 12 h before sleep,
  /// so a long night showed 6 here and 14 there); without it, the mark's.
  public static func recentDetail(_ unit: SleepUnit, drinks: Double? = nil) -> String {
    let m = unit.sleep?.mark
    let parts: [String] = [
      unit.nightsOut.isEmpty ? nil : "Night out",
      m.flatMap { $0.alcoholG >= Marks.alcoholG ? Format.drinksText(drinks ?? $0.drinks) : nil },
      m.flatMap { $0.nicotine > 0 ? "nicotine \(jsString($0.nicotine))" : nil },
      m.flatMap { $0.caffeineLate ? "caffeine" : nil },
    ].compactMap { $0 } + (m.map { $0.substances + $0.aids } ?? []) + [unit.noSleep ? "no sleep recorded" : nil].compactMap { $0 }
    return parts.joined(separator: ", ")
  }
}
