// The phone's e1RM rule (your rule 2026-12-07): a set counts when reps done +
// RIR (2 when not logged) ≤ 12. Hand values at 100 kg in decisions.md
// 2026-12-08 "The audit's food, energy, gym and nutrient numbers, step A".
import Testing

@testable import HealthCore

@Suite struct E1rmRuleTests {
  private func set(_ reps: Double, rir: Double? = nil) -> MetricSet {
    MetricSet(reps: reps, weightKg: 100, isWarmup: false, rir: rir)
  }

  @Test func countsRepsPlusReserveUpTo12() {
    // 10 reps, no RIR: 10 + 2 = 12 → 100 × (1 + 12 / 30) = 140.
    #expect(Strength.sessionE1rm([set(10)]) == 140)
    // 11 reps, no RIR: 13 → left out (it would give 143.33).
    #expect(Strength.sessionE1rm([set(11)]) == nil)
    #expect(Strength.sessionE1rm([set(12, rir: 0)]) == 140)
    #expect(Strength.sessionE1rm([set(8, rir: 4)]) == 140)
    #expect(Strength.sessionE1rm([set(10), set(11), set(12, rir: 0), set(8, rir: 4)]) == 140)
  }

  @Test func theWebRuleCountsRepsDoneOnly() {
    // The web counted 11 reps (13 with the assumed 2): 100 × (1 + 13 / 30).
    let e = Strength.sessionE1rm([set(11)], rule: .web)
    #expect(e.map { abs($0 - 143.333) < 0.001 } == true)
    #expect(Strength.sessionE1rm([set(13, rir: 0)], rule: .web) == nil)
  }
}

// The strength comparison's flat band, ±5 % (your choice 2026-12-08). By hand:
// the 8–21-day mean 100 against a last-7-day mean of 104 is +4 % → flat;
// 106 → +6 % → up; 94 → −6 % → down; 105 → +5 %, on the line → flat.
@Suite struct FlatBandTests {
  private func compare(last7: Double) -> Comparison {
    let ref = Timestamp.parse("2026-12-08T12:00:00Z")!
    return Strength.compareBlocks(
      [
        SessionValue(date: ref.addingTimeInterval(-10 * 86_400), value: 100),
        SessionValue(date: ref.addingTimeInterval(-2 * 86_400), value: last7),
      ], refDate: ref)
  }

  @Test func withinFivePercentIsFlat() {
    #expect(compare(last7: 104).direction == .flat)
    #expect(compare(last7: 106).direction == .up)
    #expect(compare(last7: 94).direction == .down)
    #expect(compare(last7: 105).direction == .flat)
    #expect(compare(last7: 104).changePct.map { abs($0 - 4) < 1e-9 } == true)
  }
}
