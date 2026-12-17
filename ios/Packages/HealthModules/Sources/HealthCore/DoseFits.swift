// Dose's three ways of reading the nights (DoseResponse.swift picks one):
// matched nights while exposed or clean nights are few, the Bayesian
// regression after, and how the exposures overlap.
import Foundation

extension Dose {
  // MARK: Matched nights

  struct Matching {
    var pairs: [(night: DoseNight, diff: Double, matches: Int)] = []
    var unmatched = 0
    var matchedClean = 0
  }

  static func dayMs(_ d: String) -> Double { parseMs("\(d)T00:00:00Z") ?? 0 }

  /// Each exposed night against the clean nights within ±60 days (`matchDays`; nil = any) and ±`bedtimeMin` of bedtime.
  static func matchNights(
    _ exposed: [DoseNight], _ clean: [DoseNight], _ outcome: DoseOutcome, matchDays: Double? = Dose.matchDays,
    bedtimeMin: Double = Dose.matchBedtimeMin
  ) -> Matching {
    var out = Matching()
    var used = Set<String>()
    for e in exposed {
      let m = clean.filter { c in
        (matchDays.map { d in abs(dayMs(c.day) - dayMs(e.day)) <= d * Stats.dayMs } ?? true)
          && abs(c.bedtimeMin! - e.bedtimeMin!) <= bedtimeMin
      }
      if m.isEmpty {
        out.unmatched += 1
        continue
      }
      for c in m { used.insert(c.day) }
      out.pairs.append((e, e.outcomes[outcome]! - Stats.mean(m.map { $0.outcomes[outcome]! })!, m.count))
    }
    out.matchedClean = used.count
    return out
  }

  static func matchedSummary(_ m: Matching, _ outcome: DoseOutcome, points: [DosePoint]) -> DoseMatched {
    let diffs = m.pairs.map(\.diff)
    return DoseMatched(
      points: points, unmatched: m.unmatched, matchedClean: m.matchedClean,
      meanDiff: Stats.mean(diffs).map { shown(outcome, $0) }, minDiff: diffs.min().map { shown(outcome, $0) },
      maxDiff: diffs.max().map { shown(outcome, $0) })
  }

  // MARK: The regression

  /// One input: its key and its value per night (model units).
  struct Term {
    let key: String
    let x: @Sendable (DoseNight) -> Double
  }

  static let bedtime = Term(key: "bedtime") { $0.bedtimeMin! / 60 }
  static let caffeineLeft = Term(key: "caffeine") { $0.caffeineLeftMg / 100 }
  static let terms: [Term] = [
    Term(key: "alcohol") { Alcohol.standardDrinks($0.alcoholG) }, Term(key: "nicotine") { $0.nicotine }, caffeineLeft, bedtime,
  ]

  /// Bayesian regression of the outcome on the terms that vary (the target always in).
  static func fitEffect(
    _ nights: [DoseNight], _ outcome: DoseOutcome, _ terms: [Term], target: String, chartX: (DoseNight) -> Double,
    toModel: (Double) -> Double
  ) -> DoseFit? {
    let preds = terms.filter { t in t.key == target || Set(nights.map(t.x)).count > 1 }
    guard let k = preds.firstIndex(where: { $0.key == target }) else { return nil }
    let ys = nights.map { $0.outcomes[outcome]! }
    let my = Stats.mean(ys)!
    let raw = (ys.reduce(0) { $0 + ($1 - my) * ($1 - my) } / Double(max(1, ys.count - 1))).squareRoot()
    let sdY = raw.isNaN || raw == 0 ? 1 : raw
    guard
      let fit = Regression.bayesLinear(
        nights.map { n in [1] + preds.map { $0.x(n) } }, ys, priorSd: [nil] + preds.map { $0.key == "bedtime" ? nil : sdY })
    else { return nil }
    let b = fit.coef[1 + k]
    let half = z95 * fit.sd[1 + k]
    let dataShare = max(0, min(1, 1 - fit.sd[1 + k] * fit.sd[1 + k] / (sdY * sdY)))
    let means = preds.map { p in Stats.mean(nights.map(p.x))! }

    let points = nights.map { n -> DosePoint in
      var v = n.outcomes[outcome]!
      for (i, p) in preds.enumerated() where i != k { v -= fit.coef[1 + i] * (p.x(n) - means[i]) }
      return DosePoint(day: n.day, x: chartX(n), y: shown(outcome, v), matches: nil)
    }
    let top = nights.map(chartX).max()!
    let line = (0...lineSteps).map { i -> DoseLinePoint in
      let x = top * Double(i) / Double(lineSteps)
      let v = [1] + preds.indices.map { $0 == k ? toModel(x) : means[$0] }
      var f = 0.0
      for (j, vj) in v.enumerated() { f += vj * fit.coef[j] }
      var variance = 0.0
      for a in v.indices { for c in v.indices { variance += v[a] * fit.cov[a][c] * v[c] } }
      let se = max(0, variance).squareRoot()
      return DoseLinePoint(
        x: x, fit: shown(outcome, f), low: shown(outcome, f - z95 * se), high: shown(outcome, f + z95 * se))
    }
    return DoseFit(
      n: fit.n,
      effect: Interval95(estimate: shown(outcome, b), low: shown(outcome, b - half), high: shown(outcome, b + half)),
      dataShare: dataShare, adjustedFor: preds.enumerated().filter { $0.offset != k }.map(\.element.key), points: points,
      line: line)
  }

  // MARK: Confounding

  /// How the analysed nights' exposures overlap.
  public static func confounding(_ nights: [DoseNight], _ opts: DoseOptions = .web) -> Confounding {
    let combos: [(Bool, Bool, Bool)] = [
      (false, false, false), (true, false, false), (false, true, false), (false, false, true),
      (true, true, false), (true, false, true), (false, true, true), (true, true, true),
    ]
    let ex = nights.map { (isExposed($0, .alcohol), isExposed($0, .nicotine), isExposed($0, .caffeine, opts)) }
    func corr(_ a: String, _ b: String, _ list: [DoseNight], _ f: (DoseNight) -> Double, _ g: (DoseNight) -> Double)
      -> Confounding.Correlation
    {
      Confounding.Correlation(
        a: a, b: b, r: list.count >= correlationNights ? Insights.pearson(list.map(f), list.map(g)) : nil, n: list.count)
    }
    let timed = nights.filter { $0.bedtimeMin != nil }
    let drinking = timed.filter { $0.alcoholG > 0 && $0.lengthMin != nil }
    let drinks: (DoseNight) -> Double = { Alcohol.standardDrinks($0.alcoholG) }
    var without: [Confounding.Without] = []
    for s in DoseSubstance.allCases {
      for t in DoseSubstance.allCases {
        if s == t || !nights.contains(where: { isExposed($0, s, opts) }) || !nights.contains(where: { isExposed($0, t, opts) }) { continue }
        let k = nights.filter { isExposed($0, s, opts) && !isExposed($0, t, opts) }.count
        without.append(Confounding.Without(with: s, without: t, nights: k, tooFew: k < separateNights))
      }
    }
    return Confounding(
      nights: nights.count,
      combos: combos.map { c in
        Confounding.Combo(alcohol: c.0, nicotine: c.1, caffeine: c.2, nights: ex.filter { $0 == c }.count)
      },
      correlations: [
        corr("alcohol", "bedtime", timed, drinks) { $0.bedtimeMin! },
        corr("alcohol", "length", drinking, drinks) { $0.lengthMin! },
        corr("bedtime", "length", drinking, { $0.bedtimeMin! }) { $0.lengthMin! },
      ], without: without, sleepLeft: AlcoholSleep.sleepLeft(nights))
  }
}
