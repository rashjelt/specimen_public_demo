// The speed audit (2026-11-12): each faster function against the code it
// replaced (kept here as the reference), on many seeded random inputs, so
// the numbers stay exactly the same.
import Foundation
import Testing

@testable import HealthCore

/// SplitMix64: the same inputs every run.
struct SeededRandom: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

private func pad(_ v: Int, _ w: Int) -> String { String(format: "%0\(w)d", v) }

/// The replaced parseMs: Foundation's formatter only.
private func slowParseMs(_ s: String) -> Double? { Timestamp.parse(s).map(epochMs) }

/// The replaced isoString.
private func slowIsoString(ms: Double) -> String {
  let whole = Int64(ms.rounded(.down))
  let (s, milli) = (whole - ((whole % 1000) + 1000) % 1000, ((whole % 1000) + 1000) % 1000)
  let base = Date(timeIntervalSince1970: Double(s) / 1000).formatted(Date.ISO8601FormatStyle())
  return "\(base.dropLast()).\(String(format: "%03lld", milli))Z"
}

@Suite struct FastTimeTests {
  @Test func parsesAsTheFormatterDoes() {
    var r = SeededRandom(state: 1)
    let zones = ["Z", "+00:00", "-00:00", "+02:00", "+03:00", "-05:30", "+05:45", "+14:00", "-12:00"]
    for _ in 0..<20_000 {
      let y = Int.random(in: 1900...2999, using: &r)
      let m = Int.random(in: 1...12, using: &r)
      let d = Int.random(in: 1...FastTime.daysInMonth(y, m), using: &r)
      let digits = Int.random(in: 0...7, using: &r)
      let fraction = digits == 0 ? "" : "." + (0..<digits).map { _ in String(Int.random(in: 0...9, using: &r)) }.joined()
      let s = "\(pad(y, 4))-\(pad(m, 2))-\(pad(d, 2))T\(pad(Int.random(in: 0...23, using: &r), 2)):"
        + "\(pad(Int.random(in: 0...59, using: &r), 2)):\(pad(Int.random(in: 0...59, using: &r), 2))\(fraction)"
        + zones.randomElement(using: &r)!
      let fast = FastTime.parseMs(s)
      #expect(fast != nil, "\(s)")
      #expect(fast == slowParseMs(s), "\(s)")
    }
  }

  @Test func leavesOtherShapesToTheFormatter() {
    for s in [
      "", "2026-11-08", "2026-11-08T10:00:00", "2026-11-08 10:00:00Z", "2026-11-08T10:00:00.Z", "2026-02-30T10:00:00Z",
      "2026-13-01T10:00:00Z", "2026-11-08T24:00:00Z", "2026-11-08T10:60:00Z", "2026-11-08T10:00:60Z", "1899-12-31T23:59:59Z",
      "2026-11-08T10:00:00+0000", "2026-11-08T10:00:00+15:00", "2026-11-08T10:00:00z", "+2026-11-08T10:00:00Z", "x",
      "2026-11-08T10:00:00.123+00:00x", "2026-11-08T10:00:00ZZ",
    ] {
      #expect(FastTime.parseMs(s) == nil, "\(s)")
      #expect(parseMs(s) == slowParseMs(s), "\(s)")
    }
  }

  @Test func writesAsTheFormatterDid() {
    var r = SeededRandom(state: 2)
    let edges: [Double] = [0, -1, 1, 951_782_400_000, 4_107_542_399_999, -2_208_988_800_000, 1_794_477_600_123.9, -0.5]
    for ms in edges + (0..<20_000).map({ _ in Double(Int64.random(in: -2_208_988_800_000..<32_503_680_000_000, using: &r)) }) {
      #expect(isoString(ms: ms) == slowIsoString(ms: ms), "\(ms)")
    }
  }

  @Test func dayKeysAsStringFormat() {
    for (y, m, d) in [(2026, 1, 1), (999, 12, 31), (2026, 11, 12), (12345, 1, 9), (0, 0, 0)] {
      #expect(FoodDay.key(y, m, d) == String(format: "%04d-%02d-%02d", y, m, d))
    }
    // The replaced addDays: a new calendar every call.
    func slowAddDays(_ day: String, _ n: Int) -> String {
      var c = Calendar(identifier: .gregorian)
      c.timeZone = TimeZone(identifier: "UTC")!
      let p = day.split(separator: "-").compactMap { Int($0) }
      let d = c.dateComponents([.year, .month, .day], from: c.date(byAdding: .day, value: n, to: c.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))!)!)
      return String(format: "%04d-%02d-%02d", d.year!, d.month!, d.day!)
    }
    var r = SeededRandom(state: 7)
    for _ in 0..<3000 {
      let day = isoString(ms: Double(Int64.random(in: 0..<4_000_000_000_000, using: &r))).prefix(10)
      let n = Int.random(in: -800...800, using: &r)
      #expect(FoodDay.addDays(String(day), n) == slowAddDays(String(day), n))
    }
    let instant = Date(timeIntervalSince1970: 1_794_477_600)
    #expect(FoodDay.dayKey(instant) == "2026-11-12" && FoodDay.foodDayKey(instant) == "2026-11-12")
  }
}

@Suite struct TimeIndexTests {
  @Test func rangesMatchAFilter() {
    var r = SeededRandom(state: 3)
    let base = 1_794_000_000_000.0
    // Ties, unparseable texts, and times in any order.
    let texts: [String?] = (0..<400).map { _ in
      let k = Int.random(in: 0..<10, using: &r)
      return k == 0 ? nil : k == 1 ? "not a time" : isoString(ms: base + Double(Int.random(in: 0..<200, using: &r)) * 60_000)
    }
    let index = TimeIndex(texts)
    for _ in 0..<500 {
      let from = base + Double(Int.random(in: -10..<210, using: &r)) * 60_000
      let to = from + Double(Int.random(in: -5..<60, using: &r)) * 60_000
      for through in [false, true] {
        let expected = texts.indices.filter { i in
          guard let t = texts[i].flatMap(parseMs) else { return false }
          return t >= from && (through ? t <= to : t < to)
        }
        #expect(index.positions(from: from, to: to, through: through) == expected)
      }
      let after = texts.compactMap { $0.flatMap(parseMs) }.filter { $0 > from }.min()
      #expect(index.first(after: from) == after)
    }
    #expect(index.positions(from: .nan, to: base * 2).isEmpty)
  }
}

@Suite struct NightBatchTests {
  /// The replaced per-night resolve.
  static func slowResolve(_ row: NightRow, logs: [String], onsets: [String?], now: Double) -> NightInfo {
    let start = parseMs(row.startedAt) ?? 0
    let own = logs.filter { l in
      guard let t = parseMs(l) else { return false }
      return t >= start && t < start + NightsOut.openNightMaxMs
    }
    let onset = sleepOnsetFor(row.startedAt, onsets)
    return NightInfo(row: row, end: NightsOut.end(row, logs: own, sleepOnset: onset, now: now), logs: own, sleepOnset: onset)
  }

  /// The replaced onset search: the first sleep onset after the night
  /// began, within `NightsOut.sleepWithinHours`.
  static func sleepOnsetFor(_ startedAt: String, _ onsets: [String?]) -> String? {
    guard let t0 = parseMs(startedAt) else { return nil }
    let limit = t0 + NightsOut.sleepWithinHours * Stats.hourMs
    var best: Double?
    for o in onsets {
      guard let o, let t = parseMs(o) else { continue }
      if t > t0 && t <= limit && (best == nil || t < best!) { best = t }
    }
    return best.map { isoString(ms: $0) }
  }

  static let base = 1_790_000_000_000.0

  static func nights(_ r: inout SeededRandom) -> [Night] {
    (0..<300).map { _ in
      let day = FoodDay.addDays("2026-01-01", Int.random(in: 0..<200, using: &r))
      let onset = parseMs("\(day)T21:00:00Z")! + Double(Int.random(in: -300..<300, using: &r)) * 60_000
      return Night(
        day: day, source: Bool.random(using: &r) ? .oura : .appleWatch, onset: Int.random(in: 0..<20, using: &r) == 0 ? nil : isoString(ms: onset),
        asleepS: 25_000, hrv: Double.random(in: 20...80, using: &r), lowestHr: Double.random(in: 45...60, using: &r),
        avgHr: 55, latencyMin: 10, efficiency: 90, deepS: 5000, remS: 6000,
        mark: Int.random(in: 0..<6, using: &r) == 0 ? NightMark(alcoholG: 20, drinks: 2, nicotine: 0) : nil)
    }
  }

  @Test func resolvesManyNightsAsOneByOne() {
    var r = SeededRandom(state: 4)
    let logs = (0..<3000).map { _ in isoString(ms: Self.base + Double(Int.random(in: 0..<200 * 24 * 60, using: &r)) * 60_000) }
    let onsets: [String?] = (0..<300).map { _ in
      Int.random(in: 0..<10, using: &r) == 0 ? nil : isoString(ms: Self.base + Double(Int.random(in: 0..<200 * 24, using: &r)) * 3_600_000)
    }
    let rows = (0..<120).map { k in
      let start = Self.base + Double(Int.random(in: 0..<200 * 24, using: &r)) * 3_600_000
      return NightRow(
        id: "n\(k)", day: FoodDay.dayKey(dateFromMs(start)), startedAt: isoString(ms: start),
        endedAt: k % 5 == 0 ? isoString(ms: start + 2 * Stats.hourMs) : nil, resumedAt: nil, endAt: nil, endSource: nil,
        confirmedAt: nil, noSleep: false)
    }
    let now = Self.base + 201 * Stats.dayMs
    let batch = NightsOut.resolve(rows, times: NightTimes(logs: logs, onsets: onsets), now: now)
    #expect(batch == rows.map { Self.slowResolve($0, logs: logs, onsets: onsets, now: now) })
  }

  @Test func baselineAsAFilterAndSort() {
    var r = SeededRandom(state: 5)
    let nights = Self.nights(&r)
    let history = NightOutcomes.SleepHistory(nights)
    for sleep in nights {
      let from = FoodDay.addDays(sleep.day, -NightOutcomes.baselineDays)
      let slow = Array(
        nights.enumerated().filter {
          $0.element.source == sleep.source && $0.element.day >= from && $0.element.day < sleep.day && $0.element.mark == nil
        }.sorted { a, b in a.element.day != b.element.day ? a.element.day > b.element.day : a.offset < b.offset }
          .map(\.element).prefix(NightOutcomes.baselineNights))
      #expect(history.baseline(sleep) == slow)
    }
  }

  /// Items switched to affect sleep, as the read gives them: a name's
  /// settings are its key's (late doses plan, 2026-11-25).
  static let items: [(name: String, item: LateDoses.Item)] = [
    ("Stim", .init(hours: 9, halfLifeHours: 8, effect: .negative)),
    ("stim ", .init(hours: 9, halfLifeHours: 8, effect: .negative)),
    ("Melatonin", .init(hours: 2, halfLifeHours: nil, effect: .positive)),
    ("Sleep aid", .init(hours: 10, halfLifeHours: 5, effect: .positive)),
    ("Other stimulant", .init(hours: 14, halfLifeHours: nil, effect: .negative)),
  ]

  @Test func marksAndSleepAfterAsBefore() {
    var r = SeededRandom(state: 6)
    let nights = Self.nights(&r)
    // Drinks and nicotine (some with a product's hours), caffeine, and switched items.
    let exposures = (0..<3000).map { _ -> Exposure in
      let at = isoString(ms: parseMs("2026-01-01T00:00:00Z")! + Double(Int.random(in: 0..<200 * 24 * 60, using: &r)) * 60_000)
      switch Int.random(in: 0..<4, using: &r) {
      case 0:
        return Exposure(
          at: at, alcoholG: Double.random(in: 0...14, using: &r), drinks: 1, nicotine: Bool.random(using: &r) ? 1 : 0,
          hours: Bool.random(using: &r) ? 0 : Double(Int.random(in: 2...12, using: &r)))
      case 1: return Exposure(at: at, alcoholG: 0, drinks: 0, nicotine: 0, caffeineMg: Double.random(in: 0...200, using: &r))
      default:
        let (name, i) = Self.items.randomElement(using: &r)!
        return Exposure(
          at: at, alcoholG: 0, drinks: 0, nicotine: 0, substance: name, hours: i.hours, doses: Double(Int.random(in: 1...2, using: &r)),
          halfLifeHours: i.halfLifeHours, effect: i.effect)
      }
    }
    func slowAt(_ onset: Double) -> NightMark? {
      var a = 0.0
      var d = 0.0
      var n = 0.0
      var caffeine: [CaffeineDose] = []
      var latest: [String: (e: Exposure, t: Double)] = [:]
      var doses: [String: [LateDoses.Dose]] = [:]
      for e in exposures {
        guard let t = parseMs(e.at) else { continue }
        if t > onset { continue }
        if let s = e.substance {
          let key = NightSummaries.supplementKey(s)
          if latest[key] == nil || t >= latest[key]!.t { latest[key] = (e, t) }
          doses[key, default: []].append(((onset - t) / Stats.hourMs, e.doses))
          continue
        }
        if t >= onset - Marks.alcoholHours * Stats.hourMs {
          a += e.alcoholG
          d += e.drinks
        }
        if t >= onset - (e.hours > 0 ? e.hours : Marks.nicotineHours) * Stats.hourMs { n += e.nicotine }
        if e.caffeineMg > 0 && t >= onset - CaffeineClearance.windowHours * Stats.hourMs {
          caffeine.append(CaffeineDose(mg: e.caffeineMg, hoursBefore: (onset - t) / Stats.hourMs))
        }
      }
      var late: [(name: String, positive: Bool)] = []
      for (key, l) in latest {
        let e = l.e
        let back = e.halfLifeHours.map { max(e.hours, LateDoses.lookBackHalfLives * $0) } ?? e.hours
        let counted = doses[key]!.filter { $0.hoursBefore <= back }
        let isLate =
          e.halfLifeHours.map { h in
            counted.reduce(0) { $0 + $1.doses * pow(0.5, $1.hoursBefore / h) } >= pow(0.5, e.hours / h)
          } ?? counted.contains { $0.hoursBefore <= e.hours }
        if isLate { late.append((e.substance!, e.effect == .positive)) }
      }
      let left = CaffeineClearance.leftOf(caffeine)
      let names = { (positive: Bool) in
        late.filter { $0.positive == positive }.map(\.name).sorted { $0.compare($1, locale: SupplementResponse.fi) == .orderedAscending }
      }
      let lateCaffeine = left >= CaffeineLevel.normal.nightMg || CaffeineBigDose.of(caffeine) != nil
      guard a >= Marks.alcoholG || n > 0 || !late.isEmpty || lateCaffeine else { return nil }
      return NightMark(
        alcoholG: a, drinks: d, nicotine: n, substances: names(false), caffeineLeftMg: left, caffeineLate: lateCaffeine,
        aids: names(true))
    }
    let index = Marks.ExposureIndex(exposures)
    var kinds = (alcohol: 0, nicotine: 0, caffeine: 0, items: 0, aids: 0)
    for n in nights {
      guard let o = n.onset.flatMap(parseMs) else { continue }
      let m = Marks.at(o, index)
      #expect(m == slowAt(o))
      kinds.alcohol += (m?.alcoholG ?? 0) >= Marks.alcoholG ? 1 : 0
      kinds.nicotine += (m?.nicotine ?? 0) > 0 ? 1 : 0
      kinds.caffeine += m?.caffeineLate == true ? 1 : 0
      kinds.items += m?.substances.isEmpty == false ? 1 : 0
      kinds.aids += m?.aids.isEmpty == false ? 1 : 0
    }
    // Every kind of late is in the cases.
    #expect(kinds.alcohol > 0 && kinds.nicotine > 0 && kinds.caffeine > 0 && kinds.items > 0 && kinds.aids > 0)
    func slowSleepAfter(_ startedAt: String) -> Int? {
      guard let t0 = parseMs(startedAt) else { return nil }
      var best: Int?
      for (i, s) in nights.enumerated() {
        guard let o = s.onset, let t = parseMs(o) else { continue }
        if t > t0 && t <= t0 + NightsOut.sleepWithinHours * Stats.hourMs && (best == nil || t < parseMs(nights[best!].onset!)!) {
          best = i
        }
      }
      return best
    }
    for k in 0..<300 {
      let at = isoString(ms: parseMs("2026-01-01T12:00:00Z")! + Double(k) * 15 * 3_600_000)
      #expect(Marks.sleepAfter(at, nights) == slowSleepAfter(at))
    }
  }

  /// The pattern flag in one pass against a recount of each night's 60
  /// recorded nights before (late doses plan, 2026-11-25).
  @Test func patternFlagAsARecount() {
    var r = SeededRandom(state: 8)
    let marks: [NightMark] = [
      NightMark(alcoholG: 20, drinks: 2, nicotine: 0), NightMark(alcoholG: 0, drinks: 0, nicotine: 1),
      NightMark(alcoholG: 0, drinks: 0, nicotine: 0, caffeineLeftMg: 90, caffeineLate: true),
      NightMark(alcoholG: 0, drinks: 0, nicotine: 0, substances: ["Stim"]),
      NightMark(alcoholG: 0, drinks: 0, nicotine: 0, substances: ["Stim"], aids: ["Melatonin"]),
      NightMark(alcoholG: 0, drinks: 0, nicotine: 1, caffeineLeftMg: 80, caffeineLate: true),
    ]
    let nights = (0..<500).map { k -> Night in
      let day = FoodDay.addDays("2025-06-01", k)
      let slept = Int.random(in: 0..<15, using: &r) != 0
      return Night(
        day: day, source: .oura, onset: slept ? "\(day)T00:00:00Z" : nil, asleepS: slept ? 27_000 : nil,
        // Late caffeine is common enough to be the pattern, the rest not.
        mark: slept && Int.random(in: 0..<3, using: &r) != 0
          ? (Int.random(in: 0..<10, using: &r) < 4 ? marks[2] : marks.randomElement(using: &r)) : nil)
    }.shuffled(using: &r)
    let flagged = LateDoses.withPatterns(nights)
    let recorded = nights.indices.filter { Readiness.slept(nights[$0]) }.sorted { nights[$0].day < nights[$1].day }
    var stays = 0
    for (p, i) in recorded.enumerated() {
      guard let m = nights[i].mark else { continue }
      let before = recorded[max(0, p - LateDoses.patternNights)..<p].map { nights[$0].mark.map(LateDoses.keys) ?? [] }
      let expected = LateDoses.keys(m).allSatisfy { k in
        Double(before.filter { $0.contains(k) }.count) > Double(before.count) * Marks.frequentShare
      }
      #expect(flagged[i].mark?.pattern == expected, "\(nights[i].day)")
      stays += expected ? 1 : 0
    }
    #expect(stays > 0 && flagged.filter { $0.mark?.pattern == false }.count > 0)
  }
}
