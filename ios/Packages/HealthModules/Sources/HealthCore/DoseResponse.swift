// Alcohol, nicotine, caffeine and sleep (step 7b). One row per analysed
// night against its own normal; matched nights while there are few exposed
// or clean nights, then the Bayesian regression (Phase 15; both in
// DoseFits.swift). Supplements and
// the caffeine half-life live in SupplementResponse.swift; the rows are
// built by DoseNights.build.
import Foundation

public enum DoseSubstance: String, Sendable, CaseIterable {
  case alcohol, nicotine, caffeine
}

/// The night's outcomes, and (supplements) the next day's steps and calories.
public enum DoseOutcome: String, Sendable, CaseIterable {
  case hrv, hr, deep, rem, latency, efficiency, readiness, steps, kcal
  public static let night: [DoseOutcome] = [.hrv, .hr, .deep, .rem, .latency, .efficiency, .readiness]
  public static let nextDay: [DoseOutcome] = [.steps, .kcal]
  public var isNextDay: Bool { self == .steps || self == .kcal }
}

/// One analysed night (DoseNight).
public struct DoseNight: Sendable, Equatable {
  public let day: String
  public let source: Device
  /// Going to bed, minutes from midnight (23:30 → −30).
  public let bedtimeMin: Double?
  public let alcoholG: Double
  public let nicotine: Double
  public let caffeineLeftMg: Double
  public let caffeineDoses: [CaffeineDose]
  /// The night's start (or first drink) → last drink, min; nil without alcohol.
  public let lengthMin: Double?
  public let nightOut: Bool
  /// Supplements by supplementKey: minutes from the last dose to sleep onset.
  public let supplements: [String: Double?]
  /// Against the night's own normal (HRV in log points); missing = nil.
  public let outcomes: [DoseOutcome: Double]
  /// The food day's last timed meal (meals only) to going to bed, min; nil without one.
  public let mealGapMin: Double?
  /// Supplements set to affect sleep and recovery (by supplementKey) taken
  /// within their hours before this sleep.
  public let affectsSleep: Set<String>
  /// Alcohol during sleep, ‰ × h, at each of AlcoholSleep.rates: zeros
  /// without alcohol, nil when unknown (no sex, weight or waking time).
  public let alcoholLoads: [Double]?

  public init(
    day: String, source: Device, bedtimeMin: Double?, alcoholG: Double, nicotine: Double, caffeineLeftMg: Double,
    caffeineDoses: [CaffeineDose], lengthMin: Double?, nightOut: Bool, supplements: [String: Double?],
    outcomes: [DoseOutcome: Double], mealGapMin: Double? = nil, affectsSleep: Set<String> = [], alcoholLoads: [Double]? = nil
  ) {
    self.alcoholLoads = alcoholLoads
    self.affectsSleep = affectsSleep
    self.day = day
    self.source = source
    self.bedtimeMin = bedtimeMin
    self.alcoholG = alcoholG
    self.nicotine = nicotine
    self.caffeineLeftMg = caffeineLeftMg
    self.caffeineDoses = caffeineDoses
    self.lengthMin = lengthMin
    self.nightOut = nightOut
    self.supplements = supplements
    self.outcomes = outcomes
    self.mealGapMin = mealGapMin
  }

  /// Taken in the waking day before this sleep.
  public func took(_ key: String) -> Bool { supplements.keys.contains(key) }
}

/// An estimate with its 95 % credible interval (shown scale).
public struct Interval95: Sendable, Equatable {
  public let estimate: Double
  public let low: Double
  public let high: Double
}

/// A dot on the chart: matched (x = dose, y = this night − its matches) or adjusted (regression).
public struct DosePoint: Sendable, Equatable, Identifiable {
  public let day: String
  public let x: Double
  public let y: Double
  /// Matched nights: how many clean nights it was compared with; nil for the regression.
  public let matches: Int?
  public var id: String { day }
}

public struct DoseLinePoint: Sendable, Equatable {
  public let x: Double
  public let fit: Double
  public let low: Double
  public let high: Double
}

public struct DoseMatched: Sendable, Equatable {
  public let points: [DosePoint]
  public let unmatched: Int
  public let matchedClean: Int
  public let meanDiff: Double?
  public let minDiff: Double?
  public let maxDiff: Double?
}

/// fitEffect's answer; `adjustedFor` holds term keys ("alcohol", "caffeine", "bedtime", …).
public struct DoseFit: Sendable, Equatable {
  public let n: Int
  public let effect: Interval95
  public let dataShare: Double
  public let adjustedFor: [String]
  public let points: [DosePoint]
  public let line: [DoseLinePoint]
}

public enum DoseKind: Sendable, Equatable {
  case none
  case matched(DoseMatched)
  /// `notAdjusted`: other substances with no nights to adjust for.
  case regression(DoseFit, notAdjusted: [DoseSubstance])
}

public struct DoseResult: Sendable, Equatable {
  public let substance: DoseSubstance
  public let outcome: DoseOutcome
  public let source: Device?
  public let nights: Int
  public let exposed: Int
  public let clean: Int
  public let kind: DoseKind
  /// Alcohol's regression: the alcohol during sleep in the same fit (AlcoholSleep.swift).
  public let load: LoadFit?
}

public struct Confounding: Sendable, Equatable {
  public struct Combo: Sendable, Equatable {
    public let alcohol, nicotine, caffeine: Bool
    public let nights: Int
  }
  public struct Correlation: Sendable, Equatable {
    public let a, b: String
    public let r: Double?
    public let n: Int
  }
  public struct Without: Sendable, Equatable {
    public let with: DoseSubstance
    public let without: DoseSubstance
    public let nights: Int
    public let tooFew: Bool
  }
  public let nights: Int
  public let combos: [Combo]
  public let correlations: [Correlation]
  public let without: [Without]
  /// With alcohol: none left by sleep vs some (AlcoholSleep.sleepLeft).
  public let sleepLeft: SleepLeft?
}

/// Caffeine-free night (batch D, your levels): caffeine left at sleep onset
/// under `freeMg` is caffeine-free, from `nightMg` a caffeine night.
public enum CaffeineLevel: String, Sendable, CaseIterable {
  case conservative, normal, liberal

  /// Caffeine still in the body at sleep onset (mg): a caffeine-free night
  /// under `free`, a caffeine night from `night`.
  public static let conservativeMg = (free: 25.0, night: 50.0)  // science: decisions.md 2026-11-22
  public static let normalMg = (free: 50.0, night: 75.0)  // science: decisions.md 2026-11-22
  public static let liberalMg = (free: 75.0, night: 100.0)  // science: decisions.md 2026-11-22

  private var mg: (free: Double, night: Double) {
    switch self {
    case .conservative: Self.conservativeMg
    case .normal: Self.normalMg
    case .liberal: Self.liberalMg
    }
  }
  public var freeMg: Double { mg.free }
  public var nightMg: Double { mg.night }
  public var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

/// Which caffeine half-life Specimen uses (Settings → Substances, 2026-11-11):
/// the one fitted from your nights (4 h until there is one), always the 4 h
/// average, or your own number.
public enum HalfLifeSource: String, Sendable, CaseIterable {
  case nights, average, own

  public static let ownRange = 1.0...24.0

  /// The half-life in use (hours). `fittedH`: the one kept from Insights;
  /// `ownH`: your number (outside 1–24 h or missing: the average).
  public func hours(fittedH: Double?, ownH: Double?) -> Double {
    switch self {
    case .nights: fittedH ?? CaffeineClearance.halfLifeHours
    case .average: CaffeineClearance.halfLifeHours
    case .own: ownH.flatMap { Self.ownRange.contains($0) ? $0 : nil } ?? CaffeineClearance.halfLifeHours
    }
  }
}

/// The analysis' caffeine limits and match window.
public struct DoseOptions: Sendable, Equatable {
  public let caffeineFreeMg: Double
  public let caffeineNightMg: Double
  /// Matched clean nights within this many days; nil = any of the nights given.
  public let matchDays: Double?
  /// Matched clean nights in bed within this many minutes of the same time.
  public let matchBedtimeMin: Double
  /// A big dose close to sleep (`CaffeineBigDose`) makes a caffeine night,
  /// as it makes the night mark late.
  public let bigDose: Bool

  public init(
    caffeineFreeMg: Double, caffeineNightMg: Double, matchDays: Double?, matchBedtimeMin: Double = Dose.matchBedtimeMin,
    bigDose: Bool = false
  ) {
    self.caffeineFreeMg = caffeineFreeMg
    self.caffeineNightMg = caffeineNightMg
    self.matchDays = matchDays
    self.matchBedtimeMin = matchBedtimeMin
    self.bigDose = bigDose
  }

  /// The fixtures' fixed options:
  /// under 25 / from 50 mg, ±60 days, bedtime ±60 min, no big-dose rule.
  public static let web = DoseOptions(caffeineFreeMg: Dose.cleanCaffeineMg, caffeineNightMg: Dose.exposedCaffeineMg, matchDays: Dose.matchDays)
  /// Specimen: the level from Settings, clean nights from the whole period
  /// shown, bedtime ±2 h (your choice, 2026-11-11: ±1 h left too few), big
  /// doses counted (the sleep plan's answer 2).
  public static func phone(_ level: CaffeineLevel) -> DoseOptions {
    DoseOptions(
      caffeineFreeMg: level.freeMg, caffeineNightMg: level.nightMg, matchDays: nil, matchBedtimeMin: Dose.phoneMatchBedtimeMin,
      bigDose: true)
  }
}

public enum Dose {
  /// The analyses' "a night with alcohol". Apart from `Marks.alcoholG`
  /// (leaving a night out of your normals) on purpose.
  public static let exposedAlcoholG = 10.0  // science: decisions.md 2026-11-21
  public static let exposedNicotine = 1.0  // science: decisions.md 2026-11-22
  /// The next four are the fixtures' `.web` options and `DoseOptions`'
  /// default only; the app passes `.phone` (Settings' caffeine level, ±2 h).
  public static let exposedCaffeineMg = 50.0  // science: decisions.md 2026-11-21
  public static let cleanCaffeineMg = 25.0  // science: decisions.md 2026-11-21
  public static let matchDays = 60.0  // science: decisions.md 2026-11-22
  public static let matchBedtimeMin = 60.0  // science: decisions.md 2026-11-22
  public static let phoneMatchBedtimeMin = 120.0  // science: decisions.md 2026-11-22
  public static let fitNights = 5  // science: decisions.md 2026-12-06
  public static let separateNights = 5  // science: decisions.md 2026-12-06
  public static let correlationNights = 5  // science: decisions.md 2026-12-06
  /// Analyses look back at most a year (method).
  public static let maxDays = 365  // science: decisions.md 2026-12-06
  static let lineSteps = 24
  static let z95 = 1.96

  /// The analysis row for one unit, or nil without a sleep (doseNight). `lastMealAt`: the
  /// evening's food day's last timed meal (2026-11-12; the fixtures' options have no meal gap).
  /// Affects sleep: the items the sleep's mark found late (never caffeine or nicotine).
  public static func doseNight(
    _ unit: SleepUnit, _ inputs: NightInputs, _ o: SleepOutcomes, steps: Double?, kcal: Double?,
    lastMealAt: String? = nil, timeZone: TimeZone = FoodDay.timeZone
  ) -> DoseNight? {
    guard let sleep = unit.sleep, !unit.noSleep else { return nil }
    var out: [DoseOutcome: Double] = [:]
    out[.hrv] = o.hrv.map { 100 * log1p($0.diff / 100) }
    out[.hr] = o.lowestHr?.diff
    out[.deep] = o.deepMin?.diff
    out[.rem] = o.remMin?.diff
    out[.latency] = o.latencyMin?.diff
    out[.efficiency] = o.efficiency?.diff
    out[.readiness] = o.readiness?.diff
    out[.steps] = steps
    out[.kcal] = kcal
    var supplements: [String: Double?] = [:]
    for i in inputs.items { supplements[i.key] = .some(i.lastToSleepMin) }
    let affects = Set(((sleep.mark?.substances ?? []) + (sleep.mark?.aids ?? [])).map(NightSummaries.supplementKey))
    return DoseNight(
      day: unit.day, source: sleep.source,
      bedtimeMin: sleep.bedtimeStart.flatMap { SleepRegularity.bedMinutes($0, timeZone: timeZone) },
      alcoholG: inputs.alcohol?.grams ?? 0, nicotine: inputs.nicotine?.units ?? 0,
      caffeineLeftMg: inputs.caffeine?.leftAtOnsetMg ?? 0, caffeineDoses: inputs.caffeine?.doses ?? [],
      lengthMin: inputs.alcohol?.durationMin, nightOut: !unit.nightsOut.isEmpty, supplements: supplements, outcomes: out,
      mealGapMin: Today.mealToBedMinutes(lastMealAt, sleep.bedtimeStart), affectsSleep: affects,
      alcoholLoads: AlcoholSleep.loads(inputs.alcohol))
  }

  /// An analysis value as shown: HRV log points → %, the rest unchanged.
  public static func shown(_ outcome: DoseOutcome, _ v: Double) -> Double { outcome == .hrv ? expm1(v / 100) * 100 : v }

  /// Standard drinks, nicotine units, mg of caffeine left.
  public static func doseOf(_ n: DoseNight, _ s: DoseSubstance) -> Double {
    switch s {
    case .alcohol: Alcohol.standardDrinks(n.alcoholG)
    case .nicotine: n.nicotine
    case .caffeine: n.caffeineLeftMg
    }
  }

  public static func isExposed(_ n: DoseNight, _ s: DoseSubstance, _ opts: DoseOptions = .web) -> Bool {
    switch s {
    case .alcohol: n.alcoholG >= exposedAlcoholG
    case .nicotine: n.nicotine >= exposedNicotine
    case .caffeine: n.caffeineLeftMg >= opts.caffeineNightMg || bigDose(n, opts)
    }
  }

  /// No alcohol, no nicotine, caffeine left at sleep onset under the
  /// caffeine-free limit, and (phone) no big dose close to sleep.
  public static func isClean(_ n: DoseNight, _ opts: DoseOptions = .web) -> Bool {
    n.alcoholG <= 0 && n.nicotine <= 0 && n.caffeineLeftMg < opts.caffeineFreeMg && !bigDose(n, opts)
  }

  static func bigDose(_ n: DoseNight, _ opts: DoseOptions) -> Bool {
    opts.bigDose && CaffeineBigDose.of(n.caffeineDoses) != nil
  }

  /// The nights of the last `days` days up to `today` (the period picked on Substances and sleep).
  public static func inPeriod(_ nights: [DoseNight], today: String, days: Int) -> [DoseNight] {
    let from = FoodDay.addDays(today, -days)
    return nights.filter { $0.day > from }
  }

  /// Nights with the outcome and a bedtime, from the device with the most of them (Oura on a tie).
  public static func analysedNights(_ nights: [DoseNight], _ outcome: DoseOutcome) -> (source: Device?, nights: [DoseNight]) {
    let ok = nights.filter { $0.outcomes[outcome] != nil && $0.bedtimeMin != nil }
    let oura = ok.filter { $0.source == .oura }.count
    let watch = ok.count - oura
    let source: Device? = ok.isEmpty ? nil : oura >= watch ? .oura : .appleWatch
    return (source, ok.filter { $0.source == source })
  }

  /// Per substance, per outcome: matched nights while there are few, then the regression.
  public static func response(
    _ all: [DoseNight], _ substance: DoseSubstance, _ outcome: DoseOutcome, _ opts: DoseOptions = .web
  ) -> DoseResult {
    let (source, nights) = analysedNights(all, outcome)
    let exposed = nights.filter { isExposed($0, substance, opts) }
    let clean = nights.filter { isClean($0, opts) }
    func result(_ kind: DoseKind, load: LoadFit? = nil) -> DoseResult {
      DoseResult(
        substance: substance, outcome: outcome, source: source, nights: nights.count, exposed: exposed.count,
        clean: clean.count, kind: kind, load: load)
    }
    func notAdjusted(_ fit: DoseFit) -> [DoseSubstance] {
      DoseSubstance.allCases.filter { $0 != substance && !fit.adjustedFor.contains($0.rawValue) }
    }
    if exposed.isEmpty { return result(.none) }
    let enough = exposed.count >= fitNights && clean.count >= fitNights
    if enough, substance == .alcohol, let both = AlcoholSleep.fits(nights, outcome) {
      return result(.regression(both.drinks, notAdjusted: notAdjusted(both.drinks)), load: both.load)
    }
    if enough,
      let fit = fitEffect(
        nights, outcome, terms, target: substance.rawValue, chartX: { doseOf($0, substance) },
        toModel: { substance == .caffeine ? $0 / 100 : $0 })
    {
      return result(.regression(fit, notAdjusted: notAdjusted(fit)))
    }
    let m = matchNights(exposed, clean, outcome, matchDays: opts.matchDays, bedtimeMin: opts.matchBedtimeMin)
    return result(
      .matched(
        matchedSummary(m, outcome, points: m.pairs.map { DosePoint(day: $0.night.day, x: doseOf($0.night, substance), y: shown(outcome, $0.diff), matches: $0.matches) })))
  }
}
