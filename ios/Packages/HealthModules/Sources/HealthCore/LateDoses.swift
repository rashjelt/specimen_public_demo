// The one rule for "late" (late doses plan 2026-11-25, "The model" rules 2,
// 3 and 6): whether an item, caffeine or nicotine taken before a sleep was
// late, the night's mark built from it, which marked nights stay in the
// normals because that substance is the user's pattern, and the logging
// status line's time (step 5). Readiness.swift keeps the mark's types and
// texts. Checked by LateDosesTests.
import Foundation

/// An item's Affects sleep effect; nil in the database means negative.
public enum SleepEffect: String, Sendable {
  case negative, positive
}

public enum LateDoses {
  /// An item with a half-life counts its doses back this many half-lives
  /// (about 3 % of a dose left).
  public static let lookBackHalfLives = 5.0  // science: decisions.md 2026-11-25
  /// A substance is the user's pattern when it was late on more than
  /// `Marks.frequentShare` of this many recorded nights before the night.
  public static let patternNights = 60  // science: decisions.md 2026-12-06

  /// An item switched to affect sleep, by supplementKey.
  public struct Item: Sendable, Equatable {
    public let hours: Double
    public let halfLifeHours: Double?
    public let effect: SleepEffect
    public init(hours: Double, halfLifeHours: Double?, effect: SleepEffect) {
      self.hours = hours
      self.halfLifeHours = halfLifeHours
      self.effect = effect
    }
  }

  /// Caffeine is late from the caffeine night level left at sleep onset,
  /// counted with the half-life in use (both Settings → Substances), or
  /// with a big dose close to sleep (`CaffeineBigDose`).
  public struct Caffeine: Sendable, Equatable {
    public let halfLifeH: Double
    public let nightMg: Double
    public init(halfLifeH: Double, nightMg: Double) {
      self.halfLifeH = halfLifeH
      self.nightMg = nightMg
    }
    /// The settings' own defaults; the fixtures' and tests' rule.
    public static let defaults = Caffeine(halfLifeH: CaffeineClearance.halfLifeHours, nightMg: CaffeineLevel.normal.nightMg)
  }

  /// A dose as the rule sees it: hours before sleep and usual doses.
  public typealias Dose = (hoursBefore: Double, doses: Double)

  /// How far back an item's doses count (h). Never shorter than its own
  /// hours, so one dose within them is late with a half-life too (rule 2).
  public static func lookBack(hours: Double, halfLifeHours: Double?) -> Double {
    halfLifeHours.map { max(hours, lookBackHalfLives * $0) } ?? hours
  }

  /// Usual doses left at sleep: Σ doses × 0.5^(hours before ÷ half-life).
  public static func leftDoses(_ doses: [Dose], halfLifeHours: Double) -> Double {
    doses.reduce(0) { $0 + $1.doses * pow(0.5, $1.hoursBefore / halfLifeHours) }
  }

  /// What one dose leaves after the item's hours: the late line, in doses.
  public static func lateLine(hours: Double, halfLifeHours: Double) -> Double { pow(0.5, hours / halfLifeHours) }

  /// Rule 2. With a half-life: the doses left at sleep reach what one dose
  /// leaves at the hours; without: a dose within the hours.
  public static func isLate(_ doses: [Dose], hours: Double, halfLifeHours: Double?) -> Bool {
    let back = lookBack(hours: hours, halfLifeHours: halfLifeHours)
    let counted = doses.filter { $0.hoursBefore >= 0 && $0.hoursBefore <= back }
    guard let h = halfLifeHours else { return counted.contains { $0.hoursBefore <= hours } }
    return leftDoses(counted, halfLifeHours: h) >= lateLine(hours: hours, halfLifeHours: h)
  }

  /// A nicotine log's hours: its product's, else the default.
  static func nicotineHours(_ e: Exposure) -> Double { e.hours > 0 ? e.hours : Marks.nicotineHours }

  /// How far back from sleep onset an exposure can count (h).
  static func reach(_ e: Exposure) -> Double {
    if e.substance != nil { return lookBack(hours: e.hours, halfLifeHours: e.halfLifeHours) }
    var h = e.alcoholG > 0 || e.drinks > 0 ? Marks.alcoholHours : 0
    if e.nicotine > 0 { h = max(h, nicotineHours(e)) }
    if e.caffeineMg > 0 { h = max(h, CaffeineClearance.windowHours) }
    return h
  }

  // MARK: Normals

  /// The mark's late substances, one key each (an item by its name's key);
  /// a mark with none known is one unknown substance, so it still leaves.
  static func keys(_ m: NightMark) -> [String] {
    var out: [String] = []
    if m.alcoholG >= Marks.alcoholG { out.append("alcohol") }
    if m.nicotine > 0 { out.append("nicotine") }
    if m.caffeineLate { out.append("caffeine") }
    // Prefixed: an item may be named "Caffeine" or "Alcohol".
    for s in m.substances + m.aids { out.append("item:" + NightSummaries.supplementKey(s)) }
    return out.isEmpty ? [""] : out
  }

  /// Alcohol, nicotine, caffeine or a stimulant was late: not a sleep aid alone.
  public static func hasNegative(_ m: NightMark) -> Bool {
    m.alcoholG >= Marks.alcoholG || m.nicotine > 0 || m.caffeineLate || !m.substances.isEmpty
  }

  /// Rule 6, once per night: a marked night stays in the normals when each
  /// of its late substances was late on more than 1 in 4 of the 60 recorded
  /// nights before it (fewer recorded: those there are). One pass in day
  /// order with running counts over a 60-night window. An unknown night
  /// (`UnknownNights`) takes its place in the 60 but is in neither number, as
  /// on the edit card (`NightReasons.lateNights`).
  public static func withPatterns(_ nights: [Night]) -> [Night] {
    let order = nights.indices.filter { Readiness.slept(nights[$0]) }
      .sorted { nights[$0].day != nights[$1].day ? nights[$0].day < nights[$1].day : $0 < $1 }
    var out = nights
    // nil: an unknown night.
    var window: [[String]?] = []
    var head = 0
    var known = 0
    var counts: [String: Int] = [:]
    for i in order {
      let late = nights[i].unknown ? nil : nights[i].mark.map(keys) ?? []
      if var m = nights[i].mark {
        let limit = Double(known) * Marks.frequentShare
        m.pattern = (late ?? []).allSatisfy { Double(counts[$0] ?? 0) > limit }
        // The card's sleep-aid share (rule 4) over the same nights.
        m.frequentAids = m.aids.map(NightSummaries.supplementKey).filter {
          !NightReasons.isRareAid(lateOn: counts["item:" + $0] ?? 0, of: known)
        }
        out[i].mark = m
      }
      window.append(late)
      if let late { known += 1; for k in late { counts[k, default: 0] += 1 } }
      if window.count - head > patternNights {
        if let old = window[head] { known -= 1; for k in old { counts[k]! -= 1 } }
        head += 1
      }
    }
    return out
  }

  // MARK: The logging status line (step 5)

  public enum Status: Sendable, Equatable {
    /// A dose from this instant (ms, exact: the line's minute is the
    /// readout's to choose) makes tonight late.
    case from(Double)
    /// The doses already taken make tonight late.
    case tonight
  }

  /// For an item's next dose before `bedtime` (ms): from when one usual dose
  /// counts as late, given the doses already taken (`at` ms, usual doses).
  public static func status(bedtime: Double, hours: Double, halfLifeHours: Double?, taken: [(at: Double, doses: Double)])
    -> Status
  {
    let doses = taken.map { (hoursBefore: (bedtime - $0.at) / Stats.hourMs, doses: $0.doses) }
    if isLate(doses, hours: hours, halfLifeHours: halfLifeHours) { return .tonight }
    var before = hours
    if let h = halfLifeHours {
      let back = lookBack(hours: hours, halfLifeHours: h)
      let left = leftDoses(doses.filter { $0.hoursBefore >= 0 && $0.hoursBefore <= back }, halfLifeHours: h)
      // One more dose x hours before bed reaches the line when 0.5^(x/h) = line − left;
      // beyond the look-back it wouldn't count, so no earlier than that.
      if left > 0 { before = min(back, -h * log2(lateLine(hours: hours, halfLifeHours: h) - left)) }
    }
    return .from(bedtime - before * Stats.hourMs)
  }

  /// Tonight's bedtime (ms): the usual bedtime's clock time in the night
  /// that ends `foodDay`. `bedMinutes` as SleepRegularity gives it (23:30 →
  /// −30, 00:30 → +30): an evening time is on the food day, a time after
  /// midnight on the next. Built from the wall clock, so a DST change that
  /// night doesn't move it. The plan's Assumed: the hint uses bedtime,
  /// while the marks use sleep onset.
  public static func tonightBedtime(foodDay: String, bedMinutes: Double, timeZone: TimeZone = FoodDay.timeZone) -> Double {
    let day = bedMinutes < 0 ? foodDay : FoodDay.addDays(foodDay, 1)
    let m = bedMinutes < 0 ? bedMinutes + 1440 : bedMinutes
    let whole = m.rounded(.down)
    return FoodDay.zonedToUtcMs(day, Int(whole) / 60, Int(whole) % 60, timeZone: timeZone) + (m - whole) * Stats.minuteMs
  }

  /// The late part of an As needed tile's second line, after its dose
  /// ("5 mg, late from 17:30"); nil without a usual bedtime. Lateness is
  /// judged on the exact boundary; only the shown time is rounded down to
  /// the half hour (17:52 shows 17:30), so a dose at the shown time is never
  /// later than the line says. Once that time has passed the line stays as
  /// it is: a dose now still counts as late from then. Once the doses taken
  /// already make tonight late, the words stay the same (the user's call
  /// 2026-12-15); `.tonight` has no time of its own, so the line shows the
  /// time one dose counts from with nothing taken: bedtime minus the item's
  /// hours (the user confirmed it, 2026-12-15).
  public static func statusLine(bedtime: Double?, item: Item, taken: [(at: Double, doses: Double)]) -> String? {
    guard let bedtime else { return nil }
    let ms: Double
    switch status(bedtime: bedtime, hours: item.hours, halfLifeHours: item.halfLifeHours, taken: taken) {
    case .tonight: ms = bedtime - item.hours * Stats.hourMs
    case .from(let from): ms = from
    }
    return "late from \(Format.clock(dateFromMs(halfHourFloor(ms))))"
  }

  /// `ms` rounded down to the half hour on the food day's clock (17:52 →
  /// 17:30, 00:10 → 00:00); a zone a quarter hour off UTC still floors to
  /// its own :00 and :30.
  public static func halfHourFloor(_ ms: Double, timeZone: TimeZone = FoodDay.timeZone) -> Double {
    let offset = Double(timeZone.secondsFromGMT(for: dateFromMs(ms))) * 1000
    let wall = ms + offset
    return (wall / FoodDay.halfHourMs).rounded(.down) * FoodDay.halfHourMs - offset
  }
}

// MARK: - A big caffeine dose close to sleep

/// Gardiner 2023's cut-offs to keep total sleep (the sleep plan's 2a): a
/// night is late with a dose this big within these hours of sleep onset,
/// whatever is left at onset.
public enum CaffeineBigDose {
  public static let large = (mg: 217.5, withinH: 13.2)  // science: decisions.md 2026-12-06
  public static let medium = (mg: 107.0, withinH: 8.8)  // science: decisions.md 2026-12-06

  /// The dose that meets a limit, or nil; the biggest when several do. A
  /// dose is all the caffeine logged at the same time (one food entry's
  /// items, or two logs at once), so the mark (one dose per entry) and the
  /// night summary (one per item) agree. Gardiner's "at least 8.8 h before
  /// bed" keeps sleep, so a dose exactly at the hours isn't late.
  public static func of(_ doses: [CaffeineDose]) -> CaffeineDose? {
    var byTime: [Double: Double] = [:]
    for d in doses where d.hoursBefore >= 0 { byTime[d.hoursBefore, default: 0] += d.mg }
    return byTime.map { CaffeineDose(mg: $0.value, hoursBefore: $0.key) }
      .filter { d in [large, medium].contains { d.mg >= $0.mg && d.hoursBefore < $0.withinH } }
      .max { $0.mg != $1.mg ? $0.mg < $1.mg : $0.hoursBefore > $1.hoursBefore }
  }
}

// MARK: - Marks

extension Marks {
  /// The mark for a sleep that began at `onset` (ms), or nil.
  public static func at(_ onset: Double, _ exposures: [Exposure], caffeine: LateDoses.Caffeine = .defaults) -> NightMark? {
    at(onset, ExposureIndex(exposures), caffeine: caffeine)
  }

  /// Exposures with their times parsed and indexed once, so each night
  /// reads only its own hours (not every exposure of the year per night).
  struct ExposureIndex {
    let exposures: [Exposure]
    let times: [Double?]
    let index: TimeIndex
    /// The longest any exposure reads back from sleep onset (h).
    let hours: Double
    init(_ exposures: [Exposure]) {
      self.exposures = exposures
      times = exposures.map { parseMs($0.at) }
      index = TimeIndex(ms: times)
      hours = max(alcoholHours, exposures.map(LateDoses.reach).max() ?? 0)
    }
  }

  static func at(_ onset: Double, _ x: ExposureIndex, caffeine rule: LateDoses.Caffeine = .defaults) -> NightMark? {
    var a = 0.0
    var d = 0.0
    var n = 0.0
    var caffeine: [CaffeineDose] = []
    // Per item key: the latest log (its name and settings) and every dose.
    var items: [String: (latest: Exposure, t: Double, doses: [LateDoses.Dose])] = [:]
    // In input order, as the sums always were.
    for k in x.index.positions(from: onset - x.hours * Stats.hourMs, to: onset, through: true) {
      guard let t = x.times[k] else { continue }
      let e = x.exposures[k]
      if t > onset { continue }
      if let s = e.substance {
        let key = NightSummaries.supplementKey(s)
        var g = items[key] ?? (e, t, [])
        if t >= g.t { (g.latest, g.t) = (e, t) }
        g.doses.append(((onset - t) / Stats.hourMs, e.doses))
        items[key] = g
        continue
      }
      if t >= onset - alcoholHours * Stats.hourMs {
        a += e.alcoholG
        d += e.drinks
      }
      if t >= onset - LateDoses.nicotineHours(e) * Stats.hourMs { n += e.nicotine }
      if e.caffeineMg > 0 && t >= onset - CaffeineClearance.windowHours * Stats.hourMs {
        caffeine.append(CaffeineDose(mg: e.caffeineMg, hoursBefore: (onset - t) / Stats.hourMs))
      }
    }
    var substances: [String] = []
    var aids: [String] = []
    for g in items.values where LateDoses.isLate(g.doses, hours: g.latest.hours, halfLifeHours: g.latest.halfLifeHours) {
      if g.latest.effect == .positive { aids.append(g.latest.substance!) } else { substances.append(g.latest.substance!) }
    }
    let left = CaffeineClearance.leftOf(caffeine, halfLifeH: rule.halfLifeH)
    let lateCaffeine = left >= rule.nightMg || CaffeineBigDose.of(caffeine) != nil
    guard a >= alcoholG || n > 0 || !substances.isEmpty || !aids.isEmpty || lateCaffeine else { return nil }
    func sorted(_ l: [String]) -> [String] { l.sorted { $0.compare($1, locale: SupplementResponse.fi) == .orderedAscending } }
    return NightMark(
      alcoholG: a, drinks: d, nicotine: n, substances: sorted(substances), caffeineLeftMg: left, caffeineLate: lateCaffeine,
      aids: sorted(aids))
  }

  /// Marked nights left out, per substance: a night stays when each of its
  /// late substances is late on more than 1 in 4 of these nights.
  public static func withoutMarked<T>(_ nights: [T], mark: (T) -> NightMark?) -> [T] {
    let late = nights.map { mark($0).map(LateDoses.keys) }
    var counts: [String: Int] = [:]
    for keys in late { for k in keys ?? [] { counts[k, default: 0] += 1 } }
    let limit = Double(nights.count) * frequentShare
    return zip(nights, late).filter { _, keys in keys?.allSatisfy { Double(counts[$0]!) > limit } ?? true }.map(\.0)
  }
}
