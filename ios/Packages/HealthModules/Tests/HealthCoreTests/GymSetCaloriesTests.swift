// A session's calories from its sets (audit 2026-12-07, G1–G4): body kg ×
// (0.085 a set, 0.17 a leg set), a warm-up 0.6 of a set, at most 6 MET over
// the gym window, 3.5 MET with no sets. Expected values worked by hand in
// docs/decisions.md 2026-12-17, all at a made-up 75 kg.
import Foundation
import HealthCore
import Testing

@Suite struct GymSetCaloriesTests {
  static let body = GymBody(kg: 75)

  static func kcal(_ sets: GymSets, minutes: Int) -> Double {
    let s = GymSession(
      start: "2026-01-05T10:00:00Z", end: isoString(ms: epochMs(Timestamp.parse("2026-01-05T10:00:00Z")!) + Double(minutes) * 60_000),
      sets: sets)
    return ActivityMinutes.sessionKcal(s, body: body)
  }

  @Test func upperSets() {
    // 75 × 0.085 × 12 = 76.5
    #expect(abs(Self.kcal(GymSets(upper: 12), minutes: 30) - 76.5) < 1e-9)
  }

  @Test func legSets() {
    // 75 × 0.17 × 18 = 229.5
    #expect(abs(Self.kcal(GymSets(leg: 18), minutes: 60) - 229.5) < 1e-9)
  }

  @Test func warmUpsCountAShareOfASet() {
    // 75 × (0.17 × 2 × 0.6 + 0.085 × 4) = 75 × 0.544 = 40.8
    #expect(abs(Self.kcal(GymSets(upper: 4, legWarmup: 2), minutes: 20) - 40.8) < 1e-9)
  }

  @Test func atMost6MetOverTheWindow() {
    // 30 leg sets would be 382.5; (6 − 1) × 75 × 20 / 60 = 125.
    #expect(abs(Self.kcal(GymSets(leg: 30), minutes: 20) - 5 * 75 * 20 / 60) < 1e-9)
    #expect(abs(Self.kcal(GymSets(leg: 30), minutes: 20) - 125) < 0.005)
  }

  @Test func noSetsIs3Point5Met() {
    // (3.5 − 1) × 75 × 45 / 60 = 140.625
    #expect(abs(Self.kcal(GymSets(), minutes: 45) - 140.625) < 1e-9)
  }

  @Test func aLegSetIsQuadsHamstringsOrGlutesFirst() {
    func kind(_ name: String, _ group: String) -> GymSets {
      var s = GymSets()
      s.add(primary: Muscles.of(name: name, muscleGroup: group, secondary: nil).primary, warmup: false)
      return s
    }
    // An older exercise stored as "Legs" resolves by its name.
    #expect(kind("Squat (Barbell)", "Legs") == GymSets(leg: 1))
    #expect(kind("Romanian Deadlift (Barbell)", "Hamstrings") == GymSets(leg: 1))
    #expect(kind("Hip Thrust (Barbell)", "Glutes") == GymSets(leg: 1))
    // Calves aren't a leg set; nor is a deleted exercise (no muscle).
    #expect(kind("Calf Raise (Machine)", "Legs") == GymSets(upper: 1))
    var gone = GymSets()
    gone.add(primary: "", warmup: true)
    #expect(gone == GymSets(upperWarmup: 1))
  }
}
