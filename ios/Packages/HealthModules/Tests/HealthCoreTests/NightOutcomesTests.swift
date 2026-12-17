// The night summary's outcomes with hand-worked values (the sleep plan's
// step F, 13a; decisions.md 2026-12-08 step F): the HRV recovery after the
// 2026-11-25 `inNormal` change, the next day against the usual days, and the
// next gym session against each exercise's trend. Before, only the fixed web
// fixture covered them.
import Foundation
import Testing

@testable import HealthCore

@Suite struct NightOutcomesTests {
  /// Normal ln HRV mean ln 50, SD 0.2: back from ln 50 − 0.5 × 0.2, that is
  /// 50 × e^−0.1 = 45.24 ms. The sleep on 10.3. had 30 ms.
  private let lnMean = log(50.0)
  private let lnSd = 0.2
  private let sleep = Night(day: "2026-03-10", source: .oura, hrv: 30)

  private func after(_ hrvs: [Double?], unknownOn: Int? = nil) -> [Night] {
    hrvs.enumerated().map { i, v in
      var n = Night(day: FoodDay.addDays("2026-03-10", i + 1), source: .oura, hrv: v)
      n.unknown = i + 1 == unknownOn
      return n
    }
  }

  private func recovery(_ nights: [Night], today: String = "2026-03-31") -> Recovery? {
    NightOutcomes.hrvRecovery(sleep, [sleep] + nights, lnMean: lnMean, lnSd: lnSd, today: today)
  }

  @Test func theHrvRecovery() {
    // 11.3. 40 ms (under 45.24), 12.3. 48 ms: back on night 2.
    #expect(recovery(after([40, 48])) == .back(2))
    // 12.3. follows a day marked not logged for substances: interrupted after 1 night.
    #expect(recovery(after([40, 48], unknownOn: 2)) == .interrupted(1))
    // Seven nights at 40 ms: not back within 7.
    #expect(recovery(after(Array(repeating: 40, count: 7))) == .notBack(7))
    // Today is 11.3.: one night seen, the rest not yet.
    #expect(recovery(after([40, 48]), today: "2026-03-11") == .notYet(1))
    // 46 ms the night itself is within (≥ 45.24).
    #expect(NightOutcomes.hrvRecovery(Night(day: "2026-03-10", source: .oura, hrv: 46), [], lnMean: lnMean, lnSd: lnSd, today: "2026-03-31") == .within)
  }

  /// 29.3. at 550 against the 28 days before: 100, 200, …, 700 on 22.–28.3.
  /// and 10 000 on 21.3., which is marked and left out. Median of the 7: 400;
  /// diff 550 − 400 = 150. Six days only: none.
  @Test func aDayAgainstTheUsualDays() {
    var values = ["2026-03-29": 550.0, "2026-03-21": 10_000]
    for k in 1...7 { values[FoodDay.addDays("2026-03-29", -k)] = Double(800 - 100 * k) }
    let v = NightOutcomes.vsUsualDays("2026-03-29", values, ["2026-03-21"])
    #expect(v == VsNormal(value: 550, normal: 400, diff: 150, sds: nil, n: 7))
    values["2026-03-22"] = nil
    #expect(NightOutcomes.vsUsualDays("2026-03-29", values, ["2026-03-21"]) == nil)
  }

  /// The next session (11.3. 17:00, 19 h after sleep onset) against each
  /// exercise's trend over the 3 sessions a week apart before it, one set of
  /// 10 reps at 0 RIR each, e1RM = kg × (1 + 10/30):
  /// A: 75, 78, 81 kg → 100, 104, 108; slope 4 per 7 days, mean 104 at
  /// −14 days, expected 104 + 4/7 × 14 = 112; 85.5 kg → 114: +1.786 %.
  /// B: 60 kg each time → 80 flat; 57 kg → 76: −5 %. Median (1.786 − 5) / 2 = −1.607 %.
  @Test func theNextSessionAgainstTheTrend() throws {
    let days = ["2026-02-18", "2026-02-25", "2026-03-04"]
    func set(_ day: String, _ ex: String, _ kg: Double) -> DeloadSet {
      DeloadSet(date: "\(day)T17:00:00.000Z", exerciseId: ex, reps: 10, weightKg: kg, isWarmup: false, rir: 0)
    }
    let sets =
      zip(days, [75.0, 78, 81]).map { set($0, "a", $1) } + days.map { set($0, "b", 60) }
      + [set("2026-03-11", "a", 85.5), set("2026-03-11", "b", 57)]
    let onset = parseMs("2026-03-10T22:00:00.000Z")!
    let r = try #require(NightOutcomes.nextSessionVsTrend(sets, onset: onset))
    #expect(r.at == "2026-03-11T17:00:00.000Z" && r.exercises == 2)
    #expect(abs(r.medianPct - (114.0 / 112 - 1 - 0.05) * 50) < 1e-6)
    // Past 72 h after onset there is no next session.
    #expect(NightOutcomes.nextSessionVsTrend(sets, onset: parseMs("2026-03-08T16:00:00.000Z")!) == nil)
  }
}
