// Step 7b's fixed answers (ios/Fixtures/web-logic.json → insights.dose):
// least squares and the Bayesian fit, Substances and sleep per substance and
// outcome (matched nights, then the regression; "none"), confounding, the
// supplement analyses with their confounding, supplement starts and the
// caffeine half-life (fitted, too few nights, same time every day).
import Foundation
import Testing

@testable import HealthCore

extension DoseOptions {
  /// The web app's level options: the phone's, without the big-dose rule
  /// the web never had (the sleep plan's step A; DoseTests checks it).
  fileprivate static func webLevel(_ level: CaffeineLevel) -> DoseOptions {
    let p = phone(level)
    return DoseOptions(
      caffeineFreeMg: p.caffeineFreeMg, caffeineNightMg: p.caffeineNightMg, matchDays: p.matchDays, matchBedtimeMin: p.matchBedtimeMin)
  }
}

private struct File: Decodable {
  struct I: Decodable { let dose: D }
  let insights: I
  static let shared: File = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url))
  }()
}

func doseClose(_ a: Double?, _ b: Double?, _ tol: Double = 1e-8) -> Bool {
  switch (a, b) {
  case (nil, nil): return true
  case (let x?, let y?): return abs(x - y) <= tol * max(1, abs(y))
  default: return false
  }
}

private func closeAll(_ a: [Double], _ b: [Double]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { doseClose($0, $1) } }

struct JDoseNight: Decodable {
  struct Dose: Decodable { let mg, hoursBefore: Double }
  let day, source: String
  let bedtimeMin: Double?
  let alcoholG, nicotine, caffeineLeftMg: Double
  let caffeineDoses: [Dose]
  let lengthMin: Double?
  let nightOut: Bool
  let supplements: [String: Double?]
  let outcomes: [String: Double?]
  var night: DoseNight {
    var o: [DoseOutcome: Double] = [:]
    for (k, v) in outcomes { if let v { o[DoseOutcome(rawValue: k)!] = v } }
    return DoseNight(
      day: day, source: Device(rawValue: source)!, bedtimeMin: bedtimeMin, alcoholG: alcoholG, nicotine: nicotine,
      caffeineLeftMg: caffeineLeftMg, caffeineDoses: caffeineDoses.map { CaffeineDose(mg: $0.mg, hoursBefore: $0.hoursBefore) },
      lengthMin: lengthMin, nightOut: nightOut, supplements: supplements, outcomes: o)
  }
  /// Same night as Swift built it (to rounding).
  func same(_ x: DoseNight) -> Bool {
    let y = night
    return x.day == y.day && x.source == y.source && doseClose(x.bedtimeMin, y.bedtimeMin) && doseClose(x.alcoholG, y.alcoholG)
      && doseClose(x.nicotine, y.nicotine) && doseClose(x.caffeineLeftMg, y.caffeineLeftMg)
      && closeAll(x.caffeineDoses.map(\.mg), y.caffeineDoses.map(\.mg))
      && closeAll(x.caffeineDoses.map(\.hoursBefore), y.caffeineDoses.map(\.hoursBefore))
      && doseClose(x.lengthMin, y.lengthMin) && x.nightOut == y.nightOut
      && Set(x.supplements.keys) == Set(y.supplements.keys)
      && x.supplements.allSatisfy { k, v in doseClose(v, y.supplements[k] ?? nil) }
      && DoseOutcome.allCases.allSatisfy { doseClose(x.outcomes[$0], y.outcomes[$0]) }
  }
}

private struct JFit: Decodable {
  let coef, se: [Double]
  let cov: [[Double]]
  let n, df: Int
  let sigma, r2: Double
}
private struct JLs: Decodable {
  let x: [[Double]]
  let y: [Double]
  let out: JFit?
}
private struct JBayesFit: Decodable {
  let coef, sd: [Double]
  let cov: [[Double]]
  let n: Int
  let sigma: Double
}
private struct JBayes: Decodable {
  let x: [[Double]]
  let y: [Double]
  let priorSd: [Double?]
  let out: JBayesFit?
}

private struct JInterval: Decodable { let estimate, low, high: Double }
private struct JPoint: Decodable {
  let day: String
  let dose, diff, y, x: Double?
  let taken: Bool?
  let matches: Int?
}
private struct JLine: Decodable { let dose, x: Double?; let fit, low, high: Double }
private struct JResult: Decodable {
  let source: String?
  let nights, exposed, clean: Int
  let kind: String
  let leftOut: Int?
  let timingMin: Double?
  let points: [JPoint]?
  let unmatched, matchedClean: Int?
  let meanDiff, minDiff, maxDiff: Double?
  let n: Int?
  let effect: JInterval?
  let dataShare: Double?
  let adjustedFor, notAdjusted: [String]?
  let line: [JLine]?

  func sameCommon(_ source: Device?, _ nights: Int, _ exposed: Int, _ clean: Int) -> Bool {
    source?.rawValue == self.source && nights == self.nights && exposed == self.exposed && clean == self.clean
  }
  func sameMatched(_ m: DoseMatched, supplement: Bool) -> Bool {
    let p = points ?? []
    return kind == "matched" && m.unmatched == unmatched && m.matchedClean == matchedClean && doseClose(m.meanDiff, meanDiff)
      && doseClose(m.minDiff, minDiff) && doseClose(m.maxDiff, maxDiff) && m.points.count == p.count
      && zip(m.points, p).allSatisfy { a, b in
        a.day == b.day && a.matches == b.matches && doseClose(a.y, b.diff) && (supplement || doseClose(a.x, b.dose))
      }
  }
  func sameFit(_ f: DoseFit, supplement: Bool) -> Bool {
    let p = points ?? []
    let l = line ?? []
    return kind == "regression" && f.n == n && doseClose(f.effect.estimate, effect?.estimate)
      && doseClose(f.effect.low, effect?.low) && doseClose(f.effect.high, effect?.high) && doseClose(f.dataShare, dataShare)
      && f.adjustedFor == adjustedFor && f.points.count == p.count
      && zip(f.points, p).allSatisfy { a, b in
        a.day == b.day && doseClose(a.y, b.y) && (supplement ? (a.x == 1) == b.taken : doseClose(a.x, b.dose))
      }
      && f.line.count == l.count
      && zip(f.line, l).allSatisfy { a, b in
        doseClose(a.x, b.dose ?? b.x) && doseClose(a.fit, b.fit) && doseClose(a.low, b.low) && doseClose(a.high, b.high)
      }
  }
}
private struct JResponse: Decodable {
  /// Batch D: Specimen's caffeine-free level (nil = the fixtures' limits and ±60 days).
  let level: String?
  var opts: DoseOptions { level.flatMap(CaffeineLevel.init(rawValue:)).map(DoseOptions.webLevel) ?? .web }
  let set, substance, outcome: String
  let out: JResult
}
private struct JCombo: Decodable {
  let alcohol, nicotine, caffeine: Bool
  let nights: Int
}
private struct JCorr: Decodable {
  let a, b: String
  let r: Double?
  let n: Int
}
private struct JWithout: Decodable {
  let with, without: String
  let nights: Int
  let tooFew: Bool
}
private struct JConfounding: Decodable {
  let nights: Int
  let combos: [JCombo]
  let correlations: [JCorr]
  let without: [JWithout]
}
private struct JConfCase: Decodable {
  /// Batch D: Specimen's caffeine-free level (nil = the fixtures' limits and ±60 days).
  let level: String?
  var opts: DoseOptions { level.flatMap(CaffeineLevel.init(rawValue:)).map(DoseOptions.webLevel) ?? .web }
  let set, outcome: String
  let out: JConfounding
}
private struct JInfo: Decodable { let key, name, since: String }
private struct JStarts: Decodable { let out: [JInfo] }
private struct JLate: Decodable { let with, withN, without, withoutN: Int }
private struct JBed: Decodable { let with, without: Double? }
private struct JTogether: Decodable {
  let key: String
  let nights, without: Int
  let tooFew: Bool
}
private struct JSuppConf: Decodable {
  let lateCaffeine: JLate
  let bedtime: JBed
  let together: [JTogether]
}
private struct JSupp: Decodable {
  /// Batch D: Specimen's caffeine-free level (nil = the fixtures' limits and ±60 days).
  let level: String?
  var opts: DoseOptions { level.flatMap(CaffeineLevel.init(rawValue:)).map(DoseOptions.webLevel) ?? .web }
  let set, key, outcome: String
  let out: JResult
  let confounding: JSuppConf
}
private struct JHalfLife: Decodable {
  struct Out: Decodable {
    let status: String
    let halfLifeH, lowH, highH, timingSdH: Double?
    let nights: Int
    let neededNights: Int?
    let reason: String?
  }
  let set: String
  let out: Out
}

private struct D: Decodable {
  let leastSquares: [JLs]
  let bayes: [JBayes]
  let nights: [JDoseNight]
  let fewCount, shortCount: Int
  let response: [JResponse]
  let confounding: [JConfCase]
  let starts: JStarts
  let supplements: [JSupp]
  let halfLife: [JHalfLife]
}

private let d = File.shared.insights.dose
private let all = d.nights.map(\.night)
private func nightsOf(_ set: String) -> [DoseNight] {
  switch set {
  case "few": Array(all.prefix(d.fewCount))
  case "short": Array(all.prefix(d.shortCount))
  case "quiet": Array(all[3..<10])
  case "sameTime": all.map { n in
      DoseNight(
        day: n.day, source: n.source, bedtimeMin: n.bedtimeMin, alcoholG: n.alcoholG, nicotine: n.nicotine,
        caffeineLeftMg: n.caffeineLeftMg,
        caffeineDoses: n.caffeineDoses.isEmpty ? [] : [CaffeineDose(mg: 80, hoursBefore: 9)], lengthMin: n.lengthMin,
        nightOut: n.nightOut, supplements: n.supplements, outcomes: n.outcomes)
    }
  default: all
  }
}

private let infos = [
  SupplementInfo(key: "magnesium", name: "Magnesium", since: "2026-06-19"),
  SupplementInfo(key: "vitamin d", name: "Vitamin D", since: "2026-05-29"),
  SupplementInfo(key: "melatonin", name: "Melatonin", since: "2026-08-28"),
  SupplementInfo(key: "zinc", name: "Zinc", since: "2026-06-01"),
]

struct DoseFixtureTests {
  @Test func leastSquaresAndBayes() {
    #expect(d.leastSquares.count == 4)
    for c in d.leastSquares {
      let f = Regression.leastSquares(c.x, c.y)
      #expect((f == nil) == (c.out == nil))
      guard let f, let o = c.out else { continue }
      #expect(closeAll(f.coef, o.coef) && closeAll(f.se, o.se) && f.n == o.n && f.df == o.df)
      #expect(doseClose(f.sigma, o.sigma) && doseClose(f.r2, o.r2) && closeAll(f.cov.flatMap { $0 }, o.cov.flatMap { $0 }))
    }
    for c in d.bayes {
      let f = Regression.bayesLinear(c.x, c.y, priorSd: c.priorSd)
      #expect((f == nil) == (c.out == nil))
      guard let f, let o = c.out else { continue }
      #expect(closeAll(f.coef, o.coef) && closeAll(f.sd, o.sd) && doseClose(f.sigma, o.sigma) && f.n == o.n)
      #expect(closeAll(f.cov.flatMap { $0 }, o.cov.flatMap { $0 }))
    }
  }

  @Test func thePeriodKeepsTheLastNDays() {
    let night = { (day: String) in
      DoseNight(
        day: day, source: .oura, bedtimeMin: 0, alcoholG: 0, nicotine: 0, caffeineLeftMg: 0, caffeineDoses: [], lengthMin: nil,
        nightOut: false, supplements: [:], outcomes: [:])
    }
    let nights = ["2026-05-15", "2026-05-16", "2026-08-13", "2026-08-14", "2026-11-11"].map(night)
    // N nights counting today: 180 days back from 2026-11-11 is 2026-05-15 (out), 90 is 2026-08-13 (out).
    #expect(Dose.inPeriod(nights, today: "2026-11-11", days: 180).map(\.day) == ["2026-05-16", "2026-08-13", "2026-08-14", "2026-11-11"])
    #expect(Dose.inPeriod(nights, today: "2026-11-11", days: 90).map(\.day) == ["2026-08-14", "2026-11-11"])
    #expect(Dose.inPeriod(nights, today: "2026-11-11", days: 365).count == 5)
  }

  @Test func thePhoneMatchesBedtimesWithinTwoHours() {
    let night = { (day: String, bed: Double, alcohol: Double, hrv: Double) in
      DoseNight(
        day: day, source: .oura, bedtimeMin: bed, alcoholG: alcohol, nicotine: 0, caffeineLeftMg: 0, caffeineDoses: [],
        lengthMin: nil, nightOut: false, supplements: [:], outcomes: [.hrv: hrv])
    }
    // A drinking night at 01:00 (60 min past midnight), clean nights 90 and 150 min earlier.
    let nights = [night("2026-11-01", 60, 30, -10), night("2026-11-02", -30, 0, 4), night("2026-11-03", -90, 0, 0)]
    guard case .matched(let phone) = Dose.response(nights, .alcohol, .hrv, .phone(.normal)).kind,
      case .matched(let web) = Dose.response(nights, .alcohol, .hrv, .web).kind
    else { return #expect(Bool(false)) }
    #expect(phone.matchedClean == 1 && phone.unmatched == 0)
    #expect(phone.points.first?.matches == 1)
    #expect(web.matchedClean == 0 && web.unmatched == 1)
  }

  @Test func substancesAndSleep() {
    #expect(d.response.count == 105)
    for c in d.response {
      let r = Dose.response(nightsOf(c.set), DoseSubstance(rawValue: c.substance)!, DoseOutcome(rawValue: c.outcome)!, c.opts)
      let label = "\(c.set) \(c.level ?? "web") \(c.substance) \(c.outcome)"
      #expect(c.out.sameCommon(r.source, r.nights, r.exposed, r.clean), "\(label)")
      switch r.kind {
      case .none: #expect(c.out.kind == "none", "\(label)")
      case .matched(let m): #expect(c.out.sameMatched(m, supplement: false), "\(label)")
      case .regression(let f, let notAdjusted):
        #expect(c.out.sameFit(f, supplement: false), "\(label)")
        #expect(notAdjusted.map(\.rawValue) == c.out.notAdjusted, "\(label)")
      }
    }
  }

  @Test func confounding() {
    for c in d.confounding {
      let x = Dose.confounding(Dose.analysedNights(nightsOf(c.set), DoseOutcome(rawValue: c.outcome)!).nights, c.opts)
      #expect(x.nights == c.out.nights)
      #expect(x.combos.map { [$0.alcohol, $0.nicotine, $0.caffeine] } == c.out.combos.map { [$0.alcohol, $0.nicotine, $0.caffeine] })
      #expect(x.combos.map(\.nights) == c.out.combos.map(\.nights))
      #expect(x.correlations.count == 3)
      for (a, b) in zip(x.correlations, c.out.correlations) {
        #expect(a.a == b.a && a.b == b.b && a.n == b.n && doseClose(a.r, b.r), "\(c.set) \(a.a)-\(a.b)")
      }
      #expect(x.without.map { "\($0.with.rawValue)-\($0.without.rawValue)-\($0.nights)-\($0.tooFew)" }
        == c.out.without.map { "\($0.with)-\($0.without)-\($0.nights)-\($0.tooFew)" })
    }
  }

  @Test func supplementStarts() {
    let out = SupplementResponse.starts(
      [
        ("Magnesium", "2026-06-19T05:00:00.000Z"), ("magnesium ", "2026-06-25T19:00:00.000Z"),
        ("Vitamin D", "2026-05-30T00:30:00.000Z"), ("Melatonin", "2026-08-28T20:00:00.000Z"),
        ("Ashwagandha", "2026-07-01T07:00:00.000Z"), ("  ", "2026-07-01T07:00:00.000Z"),
      ], before: ["vitamin d", "Ashwagandha"], fromDay: "2026-05-20")
    #expect(out.map { [$0.key, $0.name, $0.since] } == d.starts.out.map { [$0.key, $0.name, $0.since] })
  }

  @Test func supplementsAndSleep() {
    #expect(d.supplements.count == 108)
    for c in d.supplements {
      let list = nightsOf(c.set)
      let info = infos.first { $0.key == c.key }!
      let o = DoseOutcome(rawValue: c.outcome)!
      let r = SupplementResponse.response(list, info, o, c.opts)
      let label = "\(c.set) \(c.level ?? "web") \(c.key) \(c.outcome)"
      #expect(c.out.sameCommon(r.source, r.nights, r.exposed, r.clean), "\(label)")
      #expect(r.leftOut == c.out.leftOut && doseClose(r.timingMin, c.out.timingMin), "\(label)")
      switch r.kind {
      case .none: #expect(c.out.kind == "none", "\(label)")
      case .matched(let m): #expect(c.out.sameMatched(m, supplement: true), "\(label)")
      case .regression(let f): #expect(c.out.sameFit(f, supplement: true), "\(label)")
      }
      let k = SupplementResponse.confounding(
        Dose.analysedNights(SupplementResponse.nights(list, since: info.since).nights, o).nights, key: c.key, c.opts)
      let j = c.confounding
      let mine: [Int] = [k.lateCaffeineWith, k.withN, k.lateCaffeineWithout, k.withoutN]
      let web: [Int] = [j.lateCaffeine.with, j.lateCaffeine.withN, j.lateCaffeine.without, j.lateCaffeine.withoutN]
      #expect(mine == web, "\(label)")
      #expect(doseClose(k.bedtimeWith, j.bedtime.with) && doseClose(k.bedtimeWithout, j.bedtime.without), "\(label)")
      #expect(
        k.together.map { "\($0.key)-\($0.nights)-\($0.without)-\($0.tooFew)" }
          == j.together.map { "\($0.key)-\($0.nights)-\($0.without)-\($0.tooFew)" }, "\(label)")
    }
  }

  @Test func caffeineHalfLife() {
    #expect(d.halfLife.count == 3)
    for c in d.halfLife {
      switch CaffeineHalfLife.fit(nightsOf(c.set)) {
      case .fitted(let h, let low, let high, let nights):
        let same = c.out.status == "fitted" && doseClose(h, c.out.halfLifeH) && doseClose(low, c.out.lowH)
          && doseClose(high, c.out.highH)
        #expect(same, "\(c.set)")
        #expect(nights == c.out.nights)
      case .notYet(let nights, let needed, let sd, let timing):
        #expect(c.out.status == "notYet" && nights == c.out.nights && needed == c.out.neededNights, "\(c.set)")
        #expect(doseClose(sd, c.out.timingSdH) && timing == (c.out.reason == "timing"), "\(c.set)")
      }
    }
  }
}
