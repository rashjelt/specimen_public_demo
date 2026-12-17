// The made-up woman of demo mode (docs/demo-mode-plan.md, "The made-up
// woman"): the generator's settings. Her habits and numbers are made up for
// the demo; the patterns' effects are in DemoEffects.swift.
import Foundation
import HealthCore

/// A gym exercise from the built-in list: its movement, equipment, and the
/// first top set's weight and reps (`main`) or an accessory's working weight,
/// and its working sets (a main lift's warm-up comes on top).
struct DemoLift {
  let movement: String
  let equipment: String
  let kg: Double
  let reps: Int
  let main: Bool
  let sets: Int

  static func main(_ movement: String, _ equipment: String, _ kg: Double, _ reps: Int, sets: Int = 3) -> DemoLift {
    DemoLift(movement: movement, equipment: equipment, kg: kg, reps: reps, main: true, sets: sets)
  }

  static func extra(_ movement: String, _ equipment: String, _ kg: Double, _ reps: Int, sets: Int = 3) -> DemoLift {
    DemoLift(movement: movement, equipment: equipment, kg: kg, reps: reps, main: false, sets: sets)
  }
}

/// A weight phase: `days` long, at `kcal` a day against the real burn
/// (negative: a deficit). The weights follow at Energy.kcalPerKg.
struct DemoPhase {
  let days: Int
  let kcal: Double
}

struct DemoProfile {
  let sex: Sex
  let age: Int
  let heightCm: Double
  let startKg: Double
  let phases: [DemoPhase]
  /// The real burn against the app's formula (resting + activity + digestion).
  let burnOffset: Double
  let proteinG: Int
  /// Lifts get stronger by `strengthGain` over `gainDays`, then hold (her
  /// cut), and gain `lateGain` more over her last month at maintenance.
  let strengthGain: Double
  let gainDays: Int
  let lateGain: Double
  /// Monday = 0; her gym days, the templates taken in turn on them.
  let gymWeekdays: Set<Int>
  let gymHour: (weekday: Int, weekend: Int)
  let templates: [(name: String, lifts: [DemoLift])]
  let coffeeMornings: Double
  let energyMornings: Double
  let energyLunch: Double
  let lateEnergyPerWeek: Double
  /// The late energy drinks: from this minute of the day, over `lateEnergySpan` minutes.
  let lateEnergyFrom: Double
  let lateEnergySpan: Double
  /// Weekday dinners with one to three glasses of wine, per weekday.
  let dinnerDrinkDays: Double
  /// The share of nights out on a Friday (the rest on a Saturday).
  let fridayNights: Double
  /// The share of mornings with the AM supplements and of evenings with the PM one.
  let amSupplementDays: Double
  let pmSupplementNights: Double
  let drinks: ClosedRange<Int>
  /// Now and then (`bigNightShare` of nights out) a longer night of `bigNightDrinks`.
  let bigNightDrinks: ClosedRange<Int>
  let bigNightShare: Double
  /// A Saturday night out every this many weeks (most of them).
  let nightOutWeeks: Int
  /// Nights out with cigarettes, and how many.
  let cigaretteNights: Double
  let cigarettes: ClosedRange<Int>
  /// Melatonin's share of ordinary nights (never on a night out).
  let melatoninNights: Double
  let bloodPressure: (systolic: Double, diastolic: Double, pulse: Double)
  let hrv: Double
  let lowestHr: Double
  /// An ordinary night: falling asleep, efficiency, deep and REM sleep.
  let latencyMin: Double
  let efficiencyPct: Double
  let deepMin: Double
  let remMin: Double
  let steps: Double
  let activeKcal: Double
  let bedMinute: Double

  static let woman = DemoProfile(
    // 4 kg lighter than until 2026-11-29 (2 kg twice that day), and back at
    // maintenance for her last month, so she eats at it now.
    sex: .female, age: 29, heightCm: 175, startKg: 61,
    phases: [DemoPhase(days: 155, kcal: 0), DemoPhase(days: 180, kcal: -130), DemoPhase(days: 30, kcal: 0)],
    // Stronger until her cut starts (day 155), a little more in her last month.
    burnOffset: -70, proteinG: 120, strengthGain: 0.08, gainDays: 155, lateGain: 0.025,
    // Push, pull, legs in turn on 5 days a week, carried over from week to
    // week (the user's choice, 2026-11-29); Wednesday and Sunday off. Leg-heavy: leg
    // work on push and pull days too, so legs get about 15–16 hard sets a
    // week and the upper body about 10–13. No conventional deadlift. The push
    // day since 2026-11-29 (the user's list): dumbbell incline press, lateral
    // raise, machine fly, pushdown, then a dumbbell overhead press (Claude's pick,
    // for the front delts); no barbell bench. That day too: glutes and
    // hamstrings down, side delts up, back and rear delts down, chest up
    // (the sums by hand in DemoGymTests). Weighted accessories at 10 reps,
    // RIR 2 (2026-12-07, answer 6a), so 10 + 2 keeps them inside the e1RM's
    // 12 and their charts show; the bodyweight leg raise has no e1RM.
    gymWeekdays: [0, 1, 3, 4, 5], gymHour: (17, 11),
    templates: [
      ("Push", [
        .main("Incline Bench Press", "Dumbbell", 16, 8, sets: 4), .extra("Lateral Raise", "Dumbbell", 6, 10, sets: 4),
        .extra("Chest Fly", "Machine", 25, 10, sets: 4), .extra("Triceps Pushdown", "Cable", 20, 10),
        .extra("Overhead Press", "Dumbbell", 10, 10), .extra("Leg Press", "Machine", 120, 10),
        .extra("Hanging Leg Raise", "Bodyweight", 0, 12),
      ]),
      ("Pull", [
        .extra("Lat Pulldown", "Cable", 40, 10, sets: 2), .extra("Seated Row", "Cable", 35, 10, sets: 4),
        .extra("Face Pull", "Cable", 15, 10, sets: 4), .extra("Lateral Raise", "Dumbbell", 6, 10, sets: 2),
        .extra("Bicep Curl", "Dumbbell", 8, 10), .extra("Lying Leg Curl", "Machine", 30, 10),
        .extra("Hip Abduction", "Machine", 40, 10, sets: 2), .extra("Standing Calf Raise", "Machine", 60, 10),
        .extra("Crunch", "Cable", 25, 10),
      ]),
      ("Legs", [
        .main("Squat", "Barbell", 70, 5), .main("Romanian Deadlift", "Barbell", 65, 8, sets: 2),
        .main("Hip Thrust", "Barbell", 100, 8), .extra("Leg Extension", "Machine", 35, 10),
        .extra("Seated Leg Curl", "Machine", 35, 10), .extra("Seated Calf Raise", "Machine", 30, 10, sets: 4),
      ]),
    ],
    // Two late energy drinks a week between 18:00 and 19:30: the latest that
    // still leaves the 75 mg at sleep Insights counts a night by (2026-11-28),
    // no longer at 20:00 or later (review, 2026-11-29).
    coffeeMornings: 0.85, energyMornings: 0, energyLunch: 0, lateEnergyPerWeek: 2, lateEnergyFrom: 18 * 60,
    // Wine with dinner about once a week (once in two until 2026-11-29): the
    // evenings with drinks but little alcohol left at sleep that let Insights
    // tell its two alcohol lines apart.
    lateEnergySpan: 90, dinnerDrinkDays: 1.0 / 5, fridayNights: 0.35,
    // Some days without her supplements, so Insights has nights to compare (2026-11-28).
    amSupplementDays: 0.75, pmSupplementNights: 0.7,
    // Every week: every other left too few nights out in the 180 days
    // Insights opens on to find alcohol's effect (2026-11-23).
    // 2–9 drinks, 7–9 only a few nights a year (review, 2026-11-29: 9–12 was
    // a hospital night for a 60 kg woman).
    drinks: 2...6, bigNightDrinks: 7...9, bigNightShare: 0.12, nightOutWeeks: 1,
    cigaretteNights: 1.0 / 3, cigarettes: 1...4, melatoninNights: 6.0 / 30, bloodPressure: (112, 72, 62), hrv: 58, lowestHr: 52,
    // Bed by 22:30 on weekdays, so an ordinary night is about 7.5 h asleep
    // (review, 2026-11-29: 23:00 and 88 % made a 6.3 h year).
    // 93 %, so melatonin's +6 % isn't cut off by the ceiling. Falling asleep
    // 0 min before the patterns (the floor keeps a night at 2 min or more):
    // her morning coffee's remainder, a dinner under 3 h before bed and a
    // skipped magnesium or vitamin D add to most nights, and at 12 the year's
    // median was 24 min (2026-11-29).
    latencyMin: 0, efficiencyPct: 93, deepMin: 95, remMin: 120, steps: 9000, activeKcal: 380, bedMinute: 22.5 * 60)
}
