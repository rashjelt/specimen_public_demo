// What each pattern does to the demo's nights (docs/demo-mode-plan.md, "The
// patterns"): the plan's "In use" column since 2026-11-28, above its Liberal
// one and so above the evidence on purpose, so every choice in Insights shows
// a clear effect (the demo only has to show the data working). The In use
// table says for each line whether a study is behind it: a size (shown as
// its Liberal value), a direction only, none, or against the research.
// Direction only: alcohol's falling asleep and deep sleep (Ebrahim 2013),
// nicotine (Jaehne 2009: no size, nothing for heart rate or HRV), magnesium's
// falling asleep and efficiency (one small self-reported trial, Abbasi 2012).
// No study: a late meal's heart rate by timing (Shkolnik 2026 is meal size),
// the other magnesium and every vitamin D line. Alcohol's REM source is
// unverified (Gardiner 2025). Each value is yours to change.
import Foundation

enum DemoEffects {
  // Alcohol, per 1 g of alcohol per kg of body weight, scaled by each night's drinks.
  static let alcoholHrBpm = 14.0  // science: decisions.md 2026-11-28
  static let alcoholHrvMs = -21.0  // science: decisions.md 2026-11-28
  static let alcoholRemMin = -52.0  // science: decisions.md 2026-11-28
  static let alcoholDeepMin = 24.0  // science: decisions.md 2026-11-28
  static let alcoholLatencyMin = -7.0  // science: decisions.md 2026-11-28
  static let alcoholEfficiencyPct = -9.0  // science: decisions.md 2026-11-28
  /// This share of a night's alcohol effect follows the alcohol during
  /// sleep (‰ × h, `alcoholLoadPerGPerKg` of it counting as 1 g/kg), the
  /// rest the drinks.
  static let alcoholSleepShare = 0.5  // science: decisions.md 2026-11-29
  static let alcoholLoadPerGPerKg = 4.0  // science: decisions.md 2026-11-29

  // Caffeine, per 100 mg still in the body at sleep onset, scaled by it:
  // the amount Insights reports by (per 50 mg until 2026-11-29, so every
  // caffeine line read double there, falling asleep +37 min).
  static let caffeineAtSleepMg = 100.0  // science: decisions.md 2026-11-29
  static let caffeineLatencyMin = 16.0  // science: decisions.md 2026-11-28
  static let caffeineEfficiencyPct = -11.0  // science: decisions.md 2026-11-28
  static let caffeineDeepMin = -20.0  // science: decisions.md 2026-11-28
  static let caffeineRemMin = -10.0  // science: decisions.md 2026-11-28
  static let caffeineHrBpm = 3.0  // science: decisions.md 2026-11-28
  static let caffeineHrvMs = -5.0  // science: decisions.md 2026-11-28

  // Each nicotine pouch or cigarette in the evening (the 6 h before sleep onset), up to `nicotineMaxPouches`.
  static let nicotineLatencyMin = 15.0  // science: decisions.md 2026-11-28
  static let nicotineEfficiencyPct = -7.0  // science: decisions.md 2026-11-28
  static let nicotineHrBpm = 5.0  // science: decisions.md 2026-11-28
  static let nicotineHrvMs = -6.0  // science: decisions.md 2026-11-28
  static let nicotineDeepMin = -13.0  // science: decisions.md 2026-11-28
  static let nicotineRemMin = -9.0  // science: decisions.md 2026-11-28

  // The last meal under 3 h before bed.
  static let lateMealHrBpm = 5.0  // science: decisions.md 2026-11-28
  static let lateMealHrvMs = -6.0  // science: decisions.md 2026-11-28
  static let lateMealDeepMin = -16.0  // science: decisions.md 2026-11-28
  static let lateMealRemMin = -13.0  // science: decisions.md 2026-11-28
  static let lateMealLatencyMin = 6.0  // science: decisions.md 2026-11-28
  static let lateMealEfficiencyPct = -4.0  // science: decisions.md 2026-11-28

  // Melatonin 1 mg before bed. Its total sleep comes from going to bed that
  // much earlier (since 2026-11-29; added on top it made more sleep than time in bed).
  static let melatoninLatencyMin = -10.0  // science: decisions.md 2026-11-28
  static let melatoninEfficiencyPct = 6.0  // science: decisions.md 2026-11-28
  static let melatoninTotalMin = 35.0  // science: decisions.md 2026-11-28
  static let melatoninDeepMin = 11.0  // science: decisions.md 2026-11-28
  static let melatoninRemMin = 8.0  // science: decisions.md 2026-11-28
  static let melatoninHrBpm = -2.0  // science: decisions.md 2026-11-28
  static let melatoninHrvMs = 6.0  // science: decisions.md 2026-11-28

  // Magnesium in the evening: what a night with it has over a night without.
  static let magnesiumHrvMs = 7.0  // science: decisions.md 2026-11-28
  static let magnesiumHrBpm = -3.5  // science: decisions.md 2026-11-28
  static let magnesiumDeepMin = 13.0  // science: decisions.md 2026-11-28
  static let magnesiumRemMin = 15.0  // science: decisions.md 2026-11-28
  static let magnesiumLatencyMin = -5.0  // science: decisions.md 2026-11-28
  static let magnesiumEfficiencyPct = 3.5  // science: decisions.md 2026-11-28

  // Vitamin D in the morning: what the night after has over one without.
  static let vitaminDHrvMs = 6.0  // science: decisions.md 2026-11-28
  static let vitaminDHrBpm = -2.5  // science: decisions.md 2026-11-28
  static let vitaminDDeepMin = 11.0  // science: decisions.md 2026-11-28
  static let vitaminDRemMin = 14.0  // science: decisions.md 2026-11-28
  static let vitaminDLatencyMin = -4.0  // science: decisions.md 2026-11-28
  static let vitaminDEfficiencyPct = 3.0  // science: decisions.md 2026-11-28
}

/// The night-to-night noise and her other habits: made up to look like a
/// ring's nights and a person's week, not taken from studies.
enum DemoNoise {
  // A ring's readings from one ordinary night to the next (wider since 2026-11-28).
  static let hrvMs = 7.0
  /// 1.8 since 2026-11-29: with her cycle and colds moving it too, 2.2 hid vitamin D's effect.
  static let hrBpm = 1.8
  static let latencyMin = 5.0
  static let efficiencyPct = 2.5
  static let deepMin = 12.0
  static let remMin = 14.0
  static let bedMin = 25.0
  /// A day's calories around the week's plan; weekends more, weekdays less,
  /// the same week in all (so the weight still follows the phases).
  static let intakeKcal = 170.0
  static let weekendKcal = 250.0
  static let weekdayKcal = -100.0
  /// The share of the calories eaten beyond the plan so far that a day
  /// makes up, so the day-to-day spread doesn't move the weight off its phases.
  static let evenOut = 0.2
  /// At most this much a day, so a week of a cold isn't all eaten back on one Saturday.
  static let evenOutMaxKcal = 250.0
  static let dayOffKcal = 450.0
  /// Each meal's portion, up to this share either way.
  static let mealShare = 0.15
  /// A day's portions against the menu's, at most this far either way
  /// (review, 2026-11-29: unbounded it made a 1 100 kcal lunch).
  static let portionScale = 0.75...1.35
  /// A drinking day eats less, by this share of the drinks' calories; the
  /// rest is made up over the next days (review, 2026-11-29).
  static let drinkFoodShare = 0.6
  /// A morning weigh-in: the scale's own spread, and the body's water,
  /// which carries over from day to day (`waterCarry`) by `waterKg` a day.
  static let weighInKg = 0.1
  static let waterKg = 0.18
  static let waterCarry = 0.65
  /// The morning after a night of 5 or more drinks: lighter by this.
  static let afterDrinksKg = -0.3
  /// A day's active kcal against her steps' usual, and a gym session's spread.
  static let activityShare = 0.12
  static let gymKcal = 35.0

  // Her cycle (27–30 days): the ring's temperature low before ovulation,
  // up after it, with a higher heart rate and a lower HRV, and water in the
  // last days before her period. Made up, in the ranges the review gave
  // (2026-11-29); not from studies.
  static let follicularTempC = -0.12
  static let lutealTempC = 0.25
  static let lutealHrBpm = 2.0
  static let lutealHrvMs = -4.0
  static let lateLutealKg = 0.5
  /// A cold: the ring's temperature, heart rate and HRV at its worst.
  static let illTempC = 0.8
  static let illHrBpm = 8.0
  static let illHrvMs = -15.0
  /// Pouches past this many in an evening add nothing more to the night
  /// (2 since 2026-11-28: with the bigger effects a third made a night out's numbers absurd).
  static let nicotineMaxPouches = 2.0
}

/// A fixed random sequence (SplitMix64), so her year is the same
/// at every app start, only moved to end today.
struct DemoRandom {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }

  /// 0 ..< 1.
  mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }

  mutating func chance(_ p: Double) -> Bool { unit() < p }

  mutating func int(_ range: ClosedRange<Int>) -> Int { range.lowerBound + Int(next() % UInt64(range.count)) }

  /// Normal, mean 0 and the given spread (Box–Muller).
  mutating func normal(_ sd: Double) -> Double {
    let u = max(unit(), 1e-12)
    return sd * (-2 * log(u)).squareRoot() * cos(2 * .pi * unit())
  }
}
