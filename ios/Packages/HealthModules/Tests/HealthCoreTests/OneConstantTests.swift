// Copies that now read their one constant (docs/audit-one-constant-plan.md
// steps 2 and 3). Expected values worked by hand in docs/decisions.md "The
// audit's one-constant findings: built", step 2.
import Foundation
import Testing

@testable import HealthCore

@Suite struct OneConstantTests {
  /// Salt = sodium × 2.5: 400 mg sodium is 1 g salt, and back.
  @Test func saltAndSodium() {
    #expect(FoodMix.saltG(sodiumMg: 400) == 1)
    #expect(FoodMix.saltG(sodiumMg: 800) == 2)
  }

  /// Every share step has its own glyph, so a new step can't fall back to "½" unseen.
  @Test func everyShareStepHasItsGlyph() {
    let glyphs = (Muscles.shareSteps + [Muscles.fullShare]).map(Muscles.fraction)
    #expect(Set(glyphs).count == glyphs.count)
    #expect(glyphs == ["¾", "½", "¼", "1"])
  }

  /// Insights and Today fetch `Energy.historyDays`; the HRV normal (60 nights
  /// plus the recent 7) must fit inside it.
  @Test func theHistoryFetchCoversTheHrvWindow() {
    #expect(Energy.historyDays >= Readiness.baselineNights + Readiness.recentNights)
  }

  /// Red past 5 % over: 106 against 100 is over, 104 isn't, for a ring and a bar alike.
  @Test func overTargetBothForms() {
    #expect(OverTarget.isOver(ratio: 1.06) && !OverTarget.isOver(ratio: 1.04))
    #expect(OverTarget.isOver(value: 106, target: 100) && !OverTarget.isOver(value: 104, target: 100))
  }

  /// The export's notes read their constants now (step 3): the text stays
  /// word for word what it was before.
  @Test func exportNotesUnchanged() {
    let notes = Export.notes(caffeineHalfLifeH: 4)
    #expect(notes.contains("A food day runs 04:00–04:00 local time; meal times are rounded to 30 minutes and null when the meal was logged afterwards."))
    #expect(notes.contains(
      "night_after.inputs = what was had before that sleep: its waking day (from the previous sleep onset, at most 24 h) plus the night out it ended. est_bac_at_sleep_onset_permille is a rough Widmark estimate for comparing nights only; est_alcohol_during_sleep_permille_h is the same curve's area over the first 6 h of sleep, and est_hours_asleep_with_alcohol the hours at 0.05 ‰ or more in them (both at 0.15 ‰ an hour). caffeine_left_at_sleep_onset_mg uses your caffeine half-life, 4 h (Settings → Substances), over the 24 h before onset. items = supplements and medicines taken in that waking day (doses: an intake entry's doses, or a supplement food's amount in doses), with the last dose's time and minutes to sleep onset. night_after.marked = at least 10 g of alcohol in the 12 h before sleep onset, nicotine within its product's hours before (6 h by default), caffeine left at sleep onset at the caffeine night level or more, or an item set to affect sleep (a stimulant or a sleep aid) taken late; such nights are left out of the normals unless that substance was late on more than 1 in 4 of the 60 nights with recorded sleep before."
    ))
    #expect(notes.contains(
      "food_day_marks = days with 0–50 kcal and no meal that you answered: fasted (the app counts it as a logged day with its real kcal, 0 included) or not_logged (unknown, as any unlogged day). A fasted day with no entries isn't in days."
    ))
  }

  /// A drink's kcal per 100 ml: 5 % beer with 3 g carbs is 100 ml × 0.05 × 0.789
  /// = 3.945 g alcohol × 7 + 3 × 4 = 39.6 kcal.
  @Test func drinkKcal() {
    #expect(Alcohol.drinkKcal100(abv: 5, carbs: 3) == 39.6)
  }
}
