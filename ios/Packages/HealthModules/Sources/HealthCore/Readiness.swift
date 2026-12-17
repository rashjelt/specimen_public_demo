// HRV readiness for Train: nights from Oura, each marked when alcohol or
// nicotine came shortly before sleep (with the nights out's ends from
// NightsOut.swift), and the
// 7-night HRV trend against your own baseline (hrvStatus). Checked in
// FixtureTests.
import Foundation

/// Where a night or a day's activity came from. Only Oura's are read since
/// 2026-11-21; appleWatch stays for the fixed fixture's nights and days
/// (ios/Fixtures/web-logic.json), which the device-neutral logic still uses.
public enum Device: String, Sendable, Codable {
  case oura
  case appleWatch = "apple_watch"

  public var label: String { self == .oura ? "Oura" : "Apple Watch" }
}

/// One night of sleep.
public struct Night: Sendable, Equatable {
  /// Wake-up day.
  public var day: String
  public var source: Device
  public var bedtimeStart: String?
  public var bedtimeEnd: String?
  /// When sleep began: Oura's bedtime start + latency.
  public var onset: String?
  public var asleepS: Double?
  /// ms; RMSSD for Oura: compare only within one source.
  public var hrv: Double?
  public var sleepScore: Double?
  public var readiness: Double?
  public var lowestHr: Double?
  public var avgHr: Double?
  public var latencyMin: Double?
  public var efficiency: Double?
  public var deepS: Double?
  public var remS: Double?
  public var mark: NightMark?
  /// The evening was marked not logged for substances (`UnknownNights.apply`).
  public var unknown = false

  public init(
    day: String, source: Device, bedtimeStart: String? = nil, bedtimeEnd: String? = nil, onset: String? = nil,
    asleepS: Double? = nil, hrv: Double? = nil, sleepScore: Double? = nil, readiness: Double? = nil,
    lowestHr: Double? = nil, avgHr: Double? = nil, latencyMin: Double? = nil, efficiency: Double? = nil,
    deepS: Double? = nil, remS: Double? = nil, mark: NightMark? = nil
  ) {
    self.day = day
    self.source = source
    self.bedtimeStart = bedtimeStart
    self.bedtimeEnd = bedtimeEnd
    self.onset = onset
    self.asleepS = asleepS
    self.hrv = hrv
    self.sleepScore = sleepScore
    self.readiness = readiness
    self.lowestHr = lowestHr
    self.avgHr = avgHr
    self.latencyMin = latencyMin
    self.efficiency = efficiency
    self.deepS = deepS
    self.remS = remS
    self.mark = mark
  }

  /// An oura_daily row as a night.
  public static func oura(
    day: String, bedtimeStart: String?, bedtimeEnd: String?, latencyS: Double?, totalSleepS: Double?, hrv: Double?,
    sleepScore: Double?, readiness: Double?, lowestHr: Double?, avgHr: Double?, efficiency: Double?, deepS: Double?,
    remS: Double?
  ) -> Night {
    Night(
      day: day, source: .oura, bedtimeStart: bedtimeStart, bedtimeEnd: bedtimeEnd,
      onset: bedtimeStart.flatMap(parseMs).map { isoString(ms: $0 + (latencyS ?? 0) * 1000) },
      asleepS: totalSleepS, hrv: hrv, sleepScore: sleepScore, readiness: readiness, lowestHr: lowestHr, avgHr: avgHr,
      latencyMin: latencyS.map { $0 / 60 }, efficiency: efficiency, deepS: deepS, remS: remS)
  }
}

/// What made a night marked (late: `LateDoses.swift`).
public struct NightMark: Sendable, Equatable {
  public let alcoholG: Double
  public let drinks: Double
  public let nicotine: Double
  /// Items set to affect sleep negatively, late before this sleep (one
  /// name per item, its latest as logged, sorted).
  public let substances: [String]
  /// Caffeine left at sleep onset (mg), and whether that is the caffeine
  /// night level or more: the level is a setting, so the mark keeps both.
  public let caffeineLeftMg: Double
  public let caffeineLate: Bool
  /// Sleep aids: items set to affect sleep positively, late before it.
  public let aids: [String]
  /// Every late substance here is the user's pattern, so the night stays in
  /// the normals (`LateDoses.withPatterns`, set once where nights are read).
  public internal(set) var pattern = false
  /// The aids (by supplementKey) late on half or more of the same 60
  /// nights: Today's card leaves them out (`NightReasons.line`).
  public internal(set) var frequentAids: [String] = []

  init(
    alcoholG: Double, drinks: Double, nicotine: Double, substances: [String] = [], caffeineLeftMg: Double = 0,
    caffeineLate: Bool = false, aids: [String] = []
  ) {
    self.alcoholG = alcoholG
    self.drinks = drinks
    self.nicotine = nicotine
    self.substances = substances
    self.caffeineLeftMg = caffeineLeftMg
    self.caffeineLate = caffeineLate
    self.aids = aids
  }
}

/// A log as far as marks go: when, grams of alcohol and drinks (food),
/// nicotine units (intake), caffeine mg, or an item set to affect sleep.
public struct Exposure: Sendable, Equatable {
  public let at: String
  public let alcoholG: Double
  public let drinks: Double
  public let nicotine: Double
  /// The item's name as logged; nil for alcohol, caffeine and nicotine.
  public let substance: String?
  /// The item's Late within hours; for nicotine its product's
  /// hours (0, as the fixed fixtures have it: `Marks.nicotineHours`).
  public let hours: Double
  /// The item's usual doses in this log.
  public let doses: Double
  public let halfLifeHours: Double?
  public let effect: SleepEffect
  public let caffeineMg: Double
  public init(
    at: String, alcoholG: Double, drinks: Double, nicotine: Double, substance: String? = nil, hours: Double = 0,
    doses: Double = 1, halfLifeHours: Double? = nil, effect: SleepEffect = .negative, caffeineMg: Double = 0
  ) {
    self.at = at
    self.alcoholG = alcoholG
    self.drinks = drinks
    self.nicotine = nicotine
    self.substance = substance
    self.hours = hours
    self.doses = doses
    self.halfLifeHours = halfLifeHours
    self.effect = effect
    self.caffeineMg = caffeineMg
  }
}

// MARK: - Alcohol in logged items

public struct AlcoholItem: Sendable, Equatable {
  public let grams: Double
  public let unit: String
  public let abv: Double?
  public let serving: Double?
  public init(grams: Double, unit: String, abv: Double?, serving: Double?) {
    self.grams = grams
    self.unit = unit
    self.abv = abv
    self.serving = serving
  }
}

public enum Alcohol {
  public static let ethanolGPerMl = 0.789

  public static func grams(ml: Double, abv: Double) -> Double { ml * abv * ethanolGPerMl / 100 }

  /// A drink logged in grams counts 1 g as 1 ml.
  public static func itemMl(_ i: AlcoholItem) -> Double { i.unit == "ml" || i.unit == "g" ? max(0, i.grams) : 0 }

  public static func itemAlcoholG(_ i: AlcoholItem) -> Double {
    if let abv = i.abv, abv > 0 { return grams(ml: itemMl(i), abv: abv) }
    return 0
  }

  public static func itemsAlcoholG(_ items: [AlcoholItem]) -> Double { items.reduce(0) { $0 + itemAlcoholG($1) } }

  /// Amount ÷ the serving size logged with it; 1 without one; 0 without alcohol.
  public static func itemDrinks(_ i: AlcoholItem) -> Double {
    if itemAlcoholG(i) <= 0 { return 0 }
    if let s = i.serving, s > 0 { return itemMl(i) / s }
    return 1
  }

  public static func itemsDrinks(_ items: [AlcoholItem]) -> Double { items.reduce(0) { $0 + itemDrinks($1) } }
}

// MARK: - Marks

public enum Marks {
  /// Alcohol that marks a night (out of your normals). Apart from
  /// `Dose.exposedAlcoholG`, the analyses' "a night with alcohol", on purpose.
  public static let alcoholG = 10.0  // science: decisions.md 2026-11-21
  public static let alcoholHours = 12.0  // science: decisions.md 2026-11-21
  /// A nicotine product's hours when it has none of its own.
  public static let nicotineHours = 6.0  // science: decisions.md 2026-11-21
  public static let frequentShare = 0.25  // science: decisions.md 2026-11-22

  /// Index of the first sleep that began after `startedAt`, within 20 h.
  static func sleepAfter(_ startedAt: String, _ sleeps: [Night]) -> Int? {
    sleepAfter(startedAt, onsets: sleeps.map { $0.onset.flatMap(parseMs) })
  }

  /// The same with the onsets parsed once by the caller (ms; nil = none).
  static func sleepAfter(_ startedAt: String, onsets: [Double?]) -> Int? {
    guard let t0 = parseMs(startedAt) else { return nil }
    var best: (i: Int, t: Double)?
    for (i, o) in onsets.enumerated() {
      guard let t = o else { continue }
      if t > t0 && t <= t0 + NightsOut.sleepWithinHours * Stats.hourMs && (best == nil || t < best!.t) { best = (i, t) }
    }
    return best?.i
  }

  /// Sleep onset for the analysis (ms): later when a night out it ended ran past it.
  static func analysisOnset(_ sleep: Night, _ ended: [NightInfo]) -> Double? {
    guard let o = sleep.onset, var t = parseMs(o) else { return nil }
    for n in ended { if let at = n.end?.at, let e = parseMs(at) { t = max(t, e) } }
    return t
  }

  /// The ended nights out (not "no sleep") each sleep ended, by its index in
  /// `onsets`, in `nightsOut`'s order: a night out ends at the first sleep
  /// after it started (`sleepAfter`). Marks, the normals, the sleep units
  /// and the unknown nights all match nights out to sleeps by this.
  static func endedBy(_ nightsOut: [NightInfo], onsets: [Double?]) -> [Int: [NightInfo]] {
    var ended: [Int: [NightInfo]] = [:]
    for n in nightsOut where !n.row.noSleep && n.end != nil {
      if let i = sleepAfter(n.row.startedAt, onsets: onsets) { ended[i, default: []].append(n) }
    }
    return ended
  }

  /// The same nights with their marks.
  public static func mark(
    _ nights: [Night], exposures: [Exposure], nightsOut: [NightInfo], caffeine: LateDoses.Caffeine = .defaults
  ) -> [Night] {
    let ended = endedBy(nightsOut, onsets: nights.map { $0.onset.flatMap(parseMs) })
    let exposures = ExposureIndex(exposures)
    return nights.enumerated().map { i, n in
      var m = n
      m.mark = analysisOnset(n, ended[i] ?? []).flatMap { at($0, exposures, caffeine: caffeine) }
      return m
    }
  }

  /// Evenings (food days) before a sleep left out of the normals
  /// (markedEvenings over sleepUnits): a sleep's evening is the night out it
  /// ended, else the day before it.
  public static func markedEvenings(_ nights: [Night], nightsOut: [NightInfo]) -> Set<String> {
    let parsed = nights.compactMap { n in n.onset.flatMap(parseMs).map { (night: n, t: $0) } }.sorted { $0.t < $1.t }
    let sleeps = parsed.map(\.night)
    let ended = endedBy(nightsOut, onsets: parsed.map { Optional($0.t) })
    var out = Set<String>()
    for (i, s) in sleeps.enumerated() where !NightOutcomes.inNormal(s) {
      out.insert(ended[i]?.first?.row.day ?? FoodDay.addDays(s.day, -1))
    }
    return out
  }

  /// "alcohol (5 drinks)", "nicotine", "alcohol (5 drinks), nicotine,
  /// caffeine and Stimulant". Sleep aids aren't named.
  public static func text(_ m: NightMark) -> String {
    var parts: [String] = []
    if m.alcoholG >= alcoholG { parts.append("alcohol (\(Format.drinksText(m.drinks)))") }
    if m.nicotine > 0 { parts.append("nicotine") }
    if m.caffeineLate { parts.append("caffeine") }
    parts += m.substances
    return parts.count <= 1 ? (parts.first ?? "") : "\(parts.dropLast().joined(separator: ", ")) and \(parts.last!)"
  }
}

// MARK: - HRV readiness

public struct HrvStatus: Sendable, Equatable {
  public enum Trend: String, Sendable { case below, normal, above }
  public let baselineMs: Double
  public let rolling7Ms: Double
  public let baselineSdLn: Double
  public let trend: Trend
  public let lastZ: Double?
  public let acuteLow: Bool
  public let lastMark: NightMark?
  public let markedLeftOut: Int
}

public enum Readiness {
  /// The smallest worthwhile change: 0.5 SD of ln HRV (Le Meur 2013, as
  /// Buchheit 2014 reports it; unverified in Le Meur, `docs/assumed.md`).
  public static let swcSd = 0.5  // science: decisions.md 2026-11-21
  /// Last night's ln HRV this many SD under the baseline: the acute flag.
  public static let acuteSd = 1.5  // science: decisions.md 2026-11-22
  /// HRV status: the baseline is the nights before the recent ones.
  public static let baselineNights = 60  // science: decisions.md 2026-11-22
  public static let recentNights = 7  // science: decisions.md 2026-11-22
  public static let minRecent = 4  // science: decisions.md 2026-12-07
  public static let minBaseline = 14  // science: decisions.md 2026-12-07

  /// A night with any sleep in it: a recorded night.
  public static func slept(_ n: Night) -> Bool { n.bedtimeStart != nil || n.asleepS != nil || n.sleepScore != nil }

  /// One night per day: Oura's nights with any sleep in them.
  public static func sleptNights(_ oura: [Night]) -> [Night] {
    var byDay: [String: Night] = [:]
    for n in oura where slept(n) { byDay[n.day] = n }
    return byDay.values.sorted { $0.day < $1.day }
  }

  /// Baseline = the 60 nights before the last 7 (≥ 14), trend = the last 7
  /// (≥ 4) against baseline ± 0.5 SD, on ln HRV; marked nights left out.
  public static func hrvStatus(_ nights: [Night], today: String) -> HrvStatus? {
    guard let t = parseMs("\(today)T00:00:00Z") else { return nil }
    func age(_ d: String) -> Double { jsRound((t - (parseMs("\(d)T00:00:00Z") ?? 0)) / Stats.dayMs) }
    let all = nights.enumerated()
      .filter { ($0.element.hrv ?? 0) > 0 && $0.element.day <= today && age($0.element.day) < Double(baselineNights + recentNights) }
      .sorted { $0.element.day < $1.element.day || ($0.element.day == $1.element.day && $0.offset < $1.offset) }
      .map(\.element)
    // An unknown night leaves both lists and the 1 in 4 count; as the last
    // night it is left out, so no flag and no note.
    let known = all.filter { !$0.unknown }
    let used = Marks.withoutMarked(known) { $0.mark }
    let recent = used.filter { age($0.day) < Double(recentNights) }.map { log($0.hrv!) }
    let base = used.filter { age($0.day) >= Double(recentNights) }.map { log($0.hrv!) }
    if recent.count < minRecent || base.count < minBaseline { return nil }
    let baseMean = Stats.mean(base)!
    let sdLn = Stats.sd(base)
    let rolling7 = Stats.mean(recent)!
    let swc = swcSd * sdLn
    let trend: HrvStatus.Trend = rolling7 < baseMean - swc ? .below : rolling7 > baseMean + swc ? .above : .normal
    let last = all.last
    var lastZ: Double?
    if let last, age(last.day) <= 1, sdLn > 0 { lastZ = (log(last.hrv!) - baseMean) / sdLn }
    let lastLeftOut = last != nil && lastZ != nil && !used.contains { $0.day == last!.day && $0.source == last!.source }
    return HrvStatus(
      baselineMs: exp(baseMean), rolling7Ms: exp(rolling7), baselineSdLn: sdLn, trend: trend, lastZ: lastZ,
      acuteLow: lastZ != nil && lastZ! < -acuteSd && !lastLeftOut, lastMark: lastLeftOut ? last!.mark : nil,
      markedLeftOut: known.count - used.count)
  }

  /// The readiness note: the 7-night trend below normal, and/or a low night
  /// after alcohol, nicotine, caffeine or a stimulant (expected, not counted);
  /// a sleep aid alone explains no low HRV, so it gets no note.
  public static func note(_ status: HrvStatus?) -> (trendLow: Bool, markedLow: NightMark?) {
    guard let status else { return (false, nil) }
    let markedLow =
      status.lastMark.map(LateDoses.hasNegative) == true && status.lastZ != nil && status.lastZ! < -swcSd ? status.lastMark : nil
    return (status.trend == .below, markedLow)
  }
}
