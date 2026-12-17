// A demo day's meals: breakfast, lunch, a snack and dinner, scaled to the
// day's calories; now and then 1–3 snacks more, yesterday's dinner for
// lunch, or a dinner out. Made up (docs/demo-mode-plan.md, "The made-up woman").
import Foundation
import HealthCore

extension DemoYear {
  func meals(
    _ rng: inout DemoRandom, d: DemoDay, day: String, w: Int, wake: Double, bed: Double, lateWake: Bool, nightOut: Bool,
    lastEvening: Bool, isToday: Bool, lowSelenium: Bool, budget: Double, kcal: ([(String, Double)]) -> Double,
    at: (String, Double) -> Double
  ) -> [DemoMeal] {
    typealias M = DemoMenu
    // Mostly plants; a dairy day has one dairy meal, a fish day salmon for dinner.
    let lateMeal = !nightOut && rng.chance(2.0 / 7) && !lastEvening
    let skipBreakfast = (lateWake || rng.chance(0.15)) && !isToday
    let breakfasts = lowSelenium ? M.lowSeleniumBreakfasts : M.breakfasts
    let mains = lowSelenium ? M.lowSeleniumMains : M.mains
    let snacks = lowSelenium ? M.lowSeleniumSnacks : M.snacks
    let dairy = rng.chance(M.dairyDaysPerWeek / 7) && !lowSelenium ? rng.int(skipBreakfast ? 1...2 : 0...2) : nil
    let fish = rng.chance(M.fishDaysPerWeek / 7) && !lowSelenium
    let out = !lowSelenium && d.ill == 0 && rng.chance(w == 4 || w == 5 ? 0.2 : 0.04)
    // Choices added since 2026-11-29 draw from the day's own stream, so the
    // year's other draws (her nights, gym, drinks) stay as they were.
    var own = DemoRandom(seed: 0xF00D_0000 &+ UInt64(d.index))
    let yesterday = Set(days.last?.meals.map(\.name) ?? [])
    // Her last week's few dishes would otherwise come round day after day.
    func notYesterday(_ dishes: [DemoDish]) -> [DemoDish] {
      let left = dishes.filter { !yesterday.contains($0.name) }
      return lowSelenium && !left.isEmpty ? left : dishes
    }
    let breakfastPool = notYesterday(breakfasts)
    let breakfastPick = breakfastPool[rng.int(0...(breakfastPool.count - 1))]
    let breakfast = isToday ? M.todayBreakfast : dairy == 0 ? M.dairyBreakfast : breakfastPick
    // No main from yesterday but yesterday's dinner as today's lunch, so none
    // runs more than two days; on the last evening not today's fixed lunch either.
    let fresh = mains.filter { !yesterday.contains($0.name) && !(lastEvening && $0.name == M.todayLunch.name) }
    let dinners = Set((M.mains + M.lowSeleniumMains + M.restaurant + [M.fishMain, M.christmasDinner]).map(\.name))
    let yesterdayDinner = days.last?.meals.last { dinners.contains($0.name) }
    let leftover = yesterdayDinner.flatMap { y in mains.first { $0.name == y.name } }
    // The leftover's chance is drawn when it was before 2026-11-29 (yesterday's
    // last main), to keep the year's draws in step.
    let lastMain = days.last?.meals.last { m in mains.contains { $0.name == m.name } }
    let lunchPick =
      lastMain != nil && rng.chance(0.3)
      ? leftover ?? fresh[own.int(0...(fresh.count - 1))] : fresh[rng.int(0...(fresh.count - 1))]
    let lunch = isToday ? M.todayLunch : dairy == 1 ? M.dairyMain : lunchPick
    let dinnerPool = fresh.filter { $0.name != lunch.name }
    let dinner =
      day.hasSuffix("-12-24") && !lowSelenium
      ? M.christmasDinner
      : out ? M.restaurant[rng.int(0...(M.restaurant.count - 1))]
      : fish ? M.fishMain
      : dinnerPool[rng.int(0...(dinnerPool.count - 1))]
    let snackPool = notYesterday(snacks)
    let snack = isToday ? M.todaySnack : dairy == 2 ? M.dairySnack : snackPool[rng.int(0...(snackPool.count - 1))]
    // Out of a gym session's span and its margins (problem found 2026-11-29:
    // meals logged mid-session): to the nearer side, before only if that
    // leaves an hour after the meal before it. Before as well when after
    // would end past `latest`, so the move makes no late meal of its own
    // (Insights' late-meal and night-out patterns are made by the draws alone).
    let gymAt = isToday ? nil : d.gym.map { ($0.start - at(day, 0)) / 60_000 }
    func clear(_ t: Double, after prev: Double, latest: Double = .infinity) -> Double {
      guard let g = gymAt else { return t }
      let before = g - Self.mealBeforeGymMinutes
      let after = g + Self.gymMinutes + Self.mealAfterGymMinutes
      guard t > before, t < after else { return t }
      return (t - before < after - t || after > latest) && before >= prev + 60 ? before : after
    }
    let breakfastAt = wake + (isToday ? 15 : 30)
    let lunchAt =
      isToday
      ? 12.25 * 60
      : clear(lateWake ? wake + 60 + rng.normal(15) : 12 * 60 + rng.normal(20), after: skipBreakfast ? wake : breakfastAt)
    let notLate = lateMeal || nightOut ? .infinity : bed - MealTiming.splitMin - 5
    let snackAt =
      isToday ? 15 * 60 + 20 : clear(max(15.5 * 60 + rng.normal(20), lunchAt + 150), after: lunchAt, latest: notLate - 60)
    // A night out's dinner anywhere from 17:45 to 19:15 (it was 18:30 on
    // every one), half an hour before the night starts.
    let nightStart = d.night.map { ($0.start - at(day, 0)) / 60_000 } ?? .infinity
    let dinnerAt =
      isToday
      ? 19 * 60
      : clear(
        max(
          snackAt + 60,
          nightOut
            ? min(17.75 * 60 + own.unit() * 90, nightStart - 30)
            : bed - (lateMeal
              ? MealTiming.splitMin - 80 + rng.unit() * 50 : MealTiming.splitMin + 50 + rng.unit() * 60)), after: snackAt, latest: notLate)
    var plan: [(DemoDish, Double, Bool)] = [(lunch, lunchAt, false), (snack, snackAt, false), (dinner, dinnerAt, false)]
    // Breakfast skipped now and then; some days 1–3 snacks more (5–7
    // meals): the meals with enough protein vary from day to day. Never the
    // day's snack twice, chocolate at most once and not before 13, and no
    // morning snack on a day without breakfast.
    if !skipBreakfast {
      plan.insert((breakfast, breakfastAt, !isToday && breakfast.name == M.breakfasts[0].name), at: 0)
    }
    if !isToday, rng.chance(0.12) {
      var left = snacks.filter { $0.name != snack.name }
      var chocolate = false
      for minute in Self.extraSnackMinutes.prefix(rng.int(1...3))
      where minute > wake + 60 && !(skipBreakfast && minute < lunchAt) && !left.isEmpty {
        let sweet = !chocolate && minute >= 13 * 60 && rng.chance(0.3)
        chocolate = chocolate || sweet
        let dish = sweet ? M.chocolate : left.remove(at: rng.int(0...(left.count - 1)))
        plan.append((dish, clear(minute + rng.normal(15), after: 0), false))
      }
      plan.sort { $0.1 < $1.1 }
    }
    // Today at the menu's portions; other days around the day's calories, within reason.
    let range = DemoNoise.portionScale
    let scale = isToday ? 1 : min(range.upperBound, max(range.lowerBound, budget / plan.reduce(0) { $0 + kcal($1.0.items) }))
    return plan.map { dish, minute, porridge in
      // Each meal's portion its own, around the day's.
      let share = isToday ? 1 : scale * (1 + (rng.unit() * 2 - 1) * DemoNoise.mealShare)
      return DemoMeal(
        name: dish.name, at: at(day, minute), items: dish.items.map { ($0.0, Self.grams($0.0, $0.1, share)) },
        porridge: porridge)
    }
  }

  /// No meal from 45 min before a gym session to 15 min after its longest
  /// span: she doesn't train on a full stomach or eat mid-set (2026-11-29).
  static let mealBeforeGymMinutes = 45.0
  static let mealAfterGymMinutes = 15.0

  /// A food's grams at a share of the menu's: whole pieces for eggs and
  /// tortillas, half grams for salt, 5 g steps for the rest, as a person weighs them.
  static func grams(_ key: String, _ grams: Double, _ share: Double) -> Double {
    if share == 1 { return grams }
    let step = DemoMenu.pieceGrams[key] ?? 5
    return max(step, jsRound(grams * share / step) * step)
  }
}
