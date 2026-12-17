// Eating before bed (Specimen only, 2026-11-12, docs/meal-timing-plan.md):
// the same analysis as Supplements and sleep, with the hours from the last
// meal to bed in place of the supplement. Late = under 3 h. Matched nights
// while there are fewer than 5 late or 5 early nights, then the Bayesian fit
// (per hour of gap, adjusted for caffeine left and bedtime). Also the protein
// line on the same card. (Food's "Last meal by" cue was removed 2026-11-12.)
import Foundation

public struct MealTimingResult: Sendable, Equatable {
  public enum Kind: Sendable, Equatable {
    /// No late or no early nights yet: nothing to compare.
    case none
    /// Points: x the late night's gap (h), y the difference vs its matched early nights.
    case matched(DoseMatched)
    /// Effect per hour between the last meal and bed; points x = gap (h).
    case regression(DoseFit)
  }
  public let outcome: DoseOutcome
  public let source: Device?
  /// Analysed nights with a meal gap, left-out nights not counted.
  public let nights: Int
  /// Last meal under 3 h before bed.
  public let late: Int
  /// 3 h or more.
  public let early: Int
  /// Nights with a meal gap left out: a night out, alcohol, nicotine or a supplement that affects sleep.
  public let leftOut: Int
  public let kind: Kind
}

/// Days that met the daily protein target, split at 3 h.
public struct MealProtein: Sendable, Equatable {
  public let earlyMet: Int
  public let early: Int
  public let lateMet: Int
  public let late: Int
  public init(earlyMet: Int, early: Int, lateMet: Int, late: Int) {
    self.earlyMet = earlyMet
    self.early = early
    self.lateMet = lateMet
    self.late = late
  }
}

public enum MealTiming {
  /// The 3 h line (plan 5a): late under it, early from it.
  public static let splitMin = 180.0  // science: decisions.md 2026-11-22

  public static func isLate(_ gapMin: Double) -> Bool { gapMin < splitMin }

  public static func response(_ all: [DoseNight], _ outcome: DoseOutcome, _ opts: DoseOptions = .phone(.normal))
    -> MealTimingResult
  {
    let timed = all.filter { $0.mealGapMin != nil }
    let leftOut = timed.filter { SupplementResponse.isLeftOut($0) }.count
    let (source, list) = Dose.analysedNights(timed.filter { !SupplementResponse.isLeftOut($0) }, outcome)
    let late = list.filter { isLate($0.mealGapMin!) }
    let early = list.filter { !isLate($0.mealGapMin!) }
    func result(_ kind: MealTimingResult.Kind) -> MealTimingResult {
      MealTimingResult(
        outcome: outcome, source: source, nights: list.count, late: late.count, early: early.count, leftOut: leftOut,
        kind: kind)
    }
    if late.isEmpty || early.isEmpty { return result(.none) }
    let hours: @Sendable (DoseNight) -> Double = { $0.mealGapMin! / 60 }
    if late.count >= Dose.fitNights && early.count >= Dose.fitNights {
      let gap = Dose.Term(key: "meal", x: hours)
      if let fit = Dose.fitEffect(
        list, outcome, [gap, Dose.caffeineLeft, Dose.bedtime], target: "meal", chartX: hours, toModel: { $0 })
      {
        return result(
          .regression(
            DoseFit(
              n: fit.n, effect: fit.effect, dataShare: fit.dataShare, adjustedFor: fit.adjustedFor.filter { $0 != "meal" },
              points: fit.points, line: fit.line)))
      }
    }
    let m = Dose.matchNights(late, early, outcome, matchDays: opts.matchDays, bedtimeMin: opts.matchBedtimeMin)
    return result(
      .matched(
        Dose.matchedSummary(
          m, outcome,
          points: m.pairs.map {
            DosePoint(day: $0.night.day, x: hours($0.night), y: Dose.shown(outcome, $0.diff), matches: $0.matches)
          })))
  }

  /// Logged days with a timed last meal and a bedtime (a night with a meal gap)
  /// that met the daily protein target, early vs late; nil without a target.
  /// `proteinByDay`: logged food days only.
  public static func protein(_ nights: [DoseNight], proteinByDay: [String: Double], targetG: Double?) -> MealProtein? {
    guard let targetG else { return nil }
    var seen = Set<String>()
    var earlyMet = 0, early = 0, lateMet = 0, late = 0
    for n in nights {
      guard let gap = n.mealGapMin, let p = proteinByDay[n.day], seen.insert(n.day).inserted else { continue }
      let met = p >= targetG
      if isLate(gap) {
        late += 1
        if met { lateMet += 1 }
      } else {
        early += 1
        if met { earlyMet += 1 }
      }
    }
    return MealProtein(earlyMet: earlyMet, early: early, lateMet: lateMet, late: late)
  }
}
