// The demo's year as a plan, before anything is saved: each day's times,
// meals, caffeine, drinks, gym and weight, and each night's sleep with the
// patterns' effects. Pure and fixed by her seed; only `today`
// moves it. What breaks her routine (cycle, colds, a trip) is DemoLife.
import Foundation
import HealthCore

struct DemoMeal {
  let name: String
  let at: Double
  /// Food key and grams, already scaled to the day's calories.
  let items: [(key: String, grams: Double)]
  let porridge: Bool
}

struct DemoDay {
  let day: String
  let index: Int
  var wakeMs = 0.0
  var bedMs = 0.0
  var weighIn: Double?
  var kg = 0.0
  var meals: [DemoMeal] = []
  var notLogged = false
  /// Marked not logged from Food's menu (`local_day_marks`): her meals stay
  /// logged and aren't counted.
  var dayMark: (food: Bool, substances: Bool)?
  /// The last day, today: its supplements are left for whoever tries the demo.
  var isToday = false
  var coffee: [Double] = []
  var energy: [Double] = []
  var pouches: [Double] = []
  /// Only on nights out.
  var cigarettes: [Double] = []
  var melatonin: Double?
  var supplementsAm: Double?
  var supplementsPm: Double?
  /// Each drink's time and its index in `DemoLibrary.drinks`.
  var night: (start: Double, drinks: [(at: Double, kind: Int)], end: Double)?
  /// One to three glasses of wine with dinner on an evening without a night out.
  var dinnerDrinks: [(at: Double, kind: Int)] = []
  var gym: (template: String, start: Double)?
  /// What the gym session adds to the day's active kcal.
  var gymKcal = 0.0
  var bloodPressure: (at: Double, systolic: Int, diastolic: Int, pulse: Int)?
  var steps = 0.0
  var activeKcal = 0.0
  var restingKcal = 0.0
  var targetsFrom: Double?
  /// That morning: a cold's strength (0–1) and her cycle after ovulation.
  var ill = 0.0
  var luteal = false
}

struct DemoYear {
  static let days = 365
  /// When the extra snacks of a 5–7 meal day are eaten (minutes into the day).
  static let extraSnackMinutes: [Double] = [10 * 60, 14 * 60, 17 * 60]
  /// A gym session's active kcal (each one around it), and today's morning one (250, the user's number, 2026-11-29).
  static let gymKcal = 180.0
  static let todayGymKcal = 250.0
  /// The longest a session runs from its start (DemoGym squeezes a longer
  /// draw into it), so meals and the night out keep clear of it.
  static let gymMinutes = 90.0
  static let wine = DemoLibrary.drinks.firstIndex { $0.name == "White wine" }!
  /// A night out's last drink by 02:30 and bed by 03:30 (minutes from the evening's midnight;
  /// review, 2026-11-29: nights ran to 07:00).
  static let lastDrinkMinute = 26.5 * 60
  static let latestBedMinute = 27.5 * 60

  let p: DemoProfile
  /// Each drink's alcohol (g), by `DemoLibrary.drinks`' index.
  let drinkAlcoholG: [Double]
  var days: [DemoDay] = []

  init(
    _ p: DemoProfile, today: String, now: Date, per100: [String: Per100], drinks: [(kcal: Double, alcoholG: Double)]
  ) {
    self.p = p
    drinkAlcoholG = drinks.map(\.alcoholG)
    typealias N = DemoNoise
    var rng = DemoRandom(seed: 0x5EED_0001)
    let nowMs = epochMs(now)
    let keys = (0..<Self.days).map { FoodDay.addDays(today, $0 - (Self.days - 1)) }
    let life = DemoLife(days: keys)
    var kg = p.startKg
    var water = 0.0
    var phaseStart = 0
    var phase = 0
    var weekNight = 5
    var bpDay = 6
    /// Calories eaten beyond the phases' plan so far; later days even it out.
    var offPlan = 0.0
    let names = p.templates.map(\.name)
    var nextTemplate = 0
    // Today always has a session, so on a day off the schedule this week's
    // last gym day before it is the rest day instead, and Today's Monday-to-
    // Sunday count stays at her gym days a week (it read 7 of 6, 2026-11-29).
    let todayWeekday = FoodDay.weekdayIndex(keys[Self.days - 1])
    let restInstead =
      p.gymWeekdays.contains(todayWeekday)
      ? nil : p.gymWeekdays.filter { $0 < todayWeekday }.max().map { Self.days - 1 - todayWeekday + $0 }
    func kcal(_ items: [(String, Double)]) -> Double { items.reduce(0) { $0 + (per100[$1.0]?.kcal ?? 0) * $1.1 / 100 } }
    func at(_ day: String, _ minute: Double) -> Double {
      epochMs(FoodDay.instant(day, 0, 0)) + minute * 60_000
    }
    for i in 0..<Self.days {
      let day = keys[i]
      var d = DemoDay(day: day, index: i)
      if i - phaseStart >= p.phases[phase].days, phase + 1 < p.phases.count {
        phaseStart = i
        phase += 1
      }
      if i == phaseStart { d.targetsFrom = p.phases[phase].kcal }
      let w = FoodDay.weekdayIndex(day)
      // Each week: its night out on Friday or Saturday, its blood pressure on one morning.
      if w == 0 || i == 0 {
        weekNight = rng.chance(p.fridayNights) ? 4 : 5
        bpDay = rng.int(0...6)
      }
      let weekend = w >= 5
      let prev = days.last
      let prevDrinks = (prev?.night?.drinks.count ?? 0) + (prev?.dinnerDrinks.count ?? 0)
      d.ill = life.cold(i)
      d.luteal = life.luteal[i]
      let away = life.trip.contains(i)
      var wake = (weekend ? 8.5 * 60 : 7 * 60) + rng.normal(15)
      // After a night out she sleeps at least about 6.5 h, never under 6.
      if let prev, prev.night != nil {
        wake = max(wake, (prev.bedMs - at(day, 0)) / 60_000 + 6.5 * 60 + max(-25, rng.normal(20)))
      }
      // A late morning: brunch instead of breakfast, lunch and the blood pressure later.
      let lateWake = wake > 10.5 * 60
      d.wakeMs = at(day, wake)
      // Last evening is always an ordinary one (no night out, nicotine, late
      // caffeine, melatonin or late meal, her supplements taken), so Today's
      // night card opens on a normal night without a line about it (2026-11-28).
      let lastEvening = i == Self.days - 2
      let isToday = i == Self.days - 1
      // The last 7 food days and today: a week low in selenium (2026-11-29).
      let lowSelenium = i >= Self.days - 8
      let party = DemoLife.partyNight(day, weekday: w)
      let nightOut =
        !lastEvening && d.ill == 0 && !away
        && (party || (w == weekNight && (i / 7) % p.nightOutWeeks == 0 && !rng.chance(0.15)))
      // Later on Friday and Saturday evenings; later after a late morning.
      var bed = p.bedMinute + (w == 4 || w == 5 ? 40 : 0) + rng.normal(N.bedMin) + (lateWake ? 30 + rng.unit() * 30 : 0)
      d.kg = kg

      // Gym, activity and the day's burn. No gym on a holiday, with a cold,
      // away, or after a night out's late morning. Her last 7 days skip none,
      // not even on Christmas or New Year's Day (colds and the trip stay out of
      // her last two weeks anyway). Each session is the next template in turn,
      // carried over from week to week; a skipped day doesn't move it on.
      let fullWeek = i >= Self.days - 7
      let noGym = (DemoLife.holiday(day) && !fullWeek) || d.ill > 0 || away || (lateWake && prev?.night != nil && !fullWeek)
      if !isToday, p.gymWeekdays.contains(w), i != restInstead, !(rng.chance(0.08) && !fullWeek), !noGym {
        let hour = Double((weekend ? p.gymHour.weekend : p.gymHour.weekday) * 60)
        d.gym = (names[nextTemplate % names.count], at(day, max(hour + rng.normal(40), wake + 120)))
        d.gymKcal = max(100, Self.gymKcal + rng.normal(N.gymKcal))
        nextTemplate += 1
      }
      // Today: a gym session in the morning, after breakfast, so Today's
      // goal shows its 250 kcal on top of the day's activity (2026-11-29),
      // the next template in turn.
      if isToday {
        d.gym = (names[nextTemplate % names.count], at(day, wake + 45))
        d.gymKcal = Self.todayGymKcal
      }
      d.steps = max(2500, p.steps + rng.normal(2000) + (weekend ? 1500 : 0))
      if prevDrinks >= 5 { d.steps *= 0.45 + rng.unit() * 0.15 }
      if d.ill > 0 { d.steps = 2500 + rng.unit() * 2000 }
      if away { d.steps = 14_000 + rng.unit() * 4000 }
      d.activeKcal = p.activeKcal * d.steps / p.steps * max(0.75, 1 + rng.normal(N.activityShare)) + d.gymKcal
      let age = Double(p.age) - Double(Self.days - 1 - i) / 365
      d.restingKcal = Energy.mifflinStJeor(sex: p.sex, kg: kg, heightCm: p.heightCm, age: age)
      // The real burn is the app's formula (resting, activity and 10 % of
      // what's eaten) plus the person's offset, so intake = (…) / 0.9.
      // A day's spread, the weekend's extra and the making up together stay
      // within `dayOffKcal`, so no day is a 3 000 kcal one.
      let off =
        rng.normal(N.intakeKcal) + (weekend ? N.weekendKcal : N.weekdayKcal)
        - min(N.evenOutMaxKcal, max(-N.evenOutMaxKcal, N.evenOut * offPlan))
      let intake =
        ((d.restingKcal + d.activeKcal + p.burnOffset + p.phases[phase].kcal) / (1 - Energy.tefShare)
        + min(N.dayOffKcal, max(-N.dayOffKcal, off))) * (d.ill > 0 ? 0.85 : 1)

      // Caffeine, nicotine, supplements and a night out.
      if p.coffeeMornings > 0, rng.chance(p.coffeeMornings) {
        d.coffee.append(at(day, wake + 40))
        if rng.chance(0.3), !lateWake { d.coffee.append(at(day, 11 * 60 + rng.normal(20))) }
      }
      if p.energyMornings > 0, rng.chance(p.energyMornings) {
        d.energy.append(at(day, wake + 45))
        if rng.chance(p.energyLunch) { d.energy.append(at(day, 12.5 * 60 + rng.normal(15))) }
      }
      if !weekend, rng.chance(p.lateEnergyPerWeek / 5), !lastEvening, d.ill == 0 {
        d.energy.append(at(day, p.lateEnergyFrom + rng.unit() * p.lateEnergySpan))
      }
      if rng.chance(p.amSupplementDays) || lastEvening { d.supplementsAm = at(day, wake + 20) }
      var drinksKcal = 0.0
      if nightOut {
        // The start, the pace and the way home vary, so the drinks, the
        // alcohol left at sleep and the bedtime don't all move together. A
        // big night is paced slower. The last drink by 02:30, so she's in bed by 03:30.
        let big = rng.chance(p.bigNightShare)
        // Not before an hour after a Friday's gym session ends.
        let start = max(at(day, 17.5 * 60 + rng.unit() * 240), (d.gym?.start ?? 0) + (Self.gymMinutes + 60) * 60_000)
        let n = rng.int(big ? p.bigNightDrinks : p.drinks)
        var t = start + 20 * 60_000
        var drinks: [(at: Double, kind: Int)] = []
        for _ in 0..<n where t < at(day, Self.lastDrinkMinute) {
          let kind = rng.int(0...(DemoLibrary.drinks.count - 1))
          drinks.append((t, kind))
          drinksKcal += DemoLibrary.serving(DemoLibrary.drinks[kind]).kcal
          t += (big ? 35 + rng.unit() * 20 : 30 + rng.unit() * 40) * 60_000
        }
        let end = drinks.last!.at + 30 * 60_000
        d.night = (start, drinks, end)
        // Never before her usual bedtime; after a late last drink mostly soon
        // after it, now and then up to an hour and a half later. So an early
        // evening of a few drinks leaves little alcohol for the night, and
        // Insights can tell the drinks from the alcohol left during sleep.
        let home = rng.unit()
        let last = (drinks.last!.at - at(day, 0)) / 60_000
        bed = max(bed, min(last + 30 + (big ? home * 60 : home * home * 90), max(last + 30, Self.latestBedMinute)))
        // A pouch or two most nights out, now and then 3–5.
        if rng.chance(0.5) {
          let k = rng.chance(0.3) ? rng.int(3...5) : rng.int(1...2)
          d.pouches = (0..<k).map { _ in start + rng.unit() * (end - start) }.sorted()
        }
        if rng.chance(p.cigaretteNights) {
          d.cigarettes = (0..<rng.int(p.cigarettes)).map { _ in start + rng.unit() * (end - start) }.sorted()
        }
      } else if !lastEvening {
        // One pouch, now and then two over the day.
        if rng.chance(1.0 / 7) {
          let from = max(12 * 60, wake + 60)
          d.pouches =
            rng.chance(0.75)
            ? [at(day, 20 * 60 + rng.unit() * 120)]
            : (0..<2).map { _ in at(day, from + rng.unit() * (bed - 30 - from)) }.sorted()
        }
        // Melatonin nights start earlier: what it adds to her sleep (DemoEffects).
        if rng.chance(p.melatoninNights) {
          bed -= DemoEffects.melatoninTotalMin
          d.melatonin = at(day, bed - 30)
        }
      }
      d.bedMs = at(day, bed)
      if rng.chance(p.pmSupplementNights) || lastEvening { d.supplementsPm = at(day, bed - 45) }
      // One to three glasses with dinner about once a week, and two twice while away.
      let tripDay = i - life.trip.lowerBound
      let wineGlasses =
        away && (tripDay == 2 || tripDay == 5)
        ? 2 : !nightOut && !weekend && !lastEvening && d.ill == 0 && rng.chance(p.dinnerDrinkDays) ? rng.int(1...3) : 0
      drinksKcal += Double(wineGlasses) * DemoLibrary.serving(DemoLibrary.drinks[Self.wine]).kcal

      d.meals = meals(
        &rng, d: d, day: day, w: w, wake: wake, bed: bed, lateWake: lateWake, nightOut: nightOut, lastEvening: lastEvening,
        isToday: isToday, lowSelenium: lowSelenium, budget: intake - N.drinkFoodShare * drinksKcal, kcal: kcal, at: at)
      if let dinner = d.meals.last(where: { $0.at > at(day, 17 * 60) }) ?? d.meals.last {
        d.dinnerDrinks = (0..<wineGlasses).map { (dinner.at + Double(10 + 40 * $0) * 60_000, Self.wine) }
      }
      d.notLogged = life.unlogged.contains(i)
      if i == DemoLife.foodMark { d.dayMark = (food: true, substances: false) }
      if i == DemoLife.foodAndSubstancesMark { d.dayMark = (food: true, substances: true) }

      // Her water carries over from day to day; her period's last days and a
      // night of drinks move it.
      water = N.waterCarry * water + rng.normal(N.waterKg)
      let body = water + (life.lateLuteal[i] ? N.lateLutealKg : 0) + (prevDrinks >= 5 ? N.afterDrinksKg : 0)
      if rng.chance(5.0 / 7), !away {
        // Today's within 0.3 kg of her weight: it's the first weigh-in a visitor sees.
        let off = body + rng.normal(N.weighInKg)
        d.weighIn = jsRound((kg + (isToday ? min(0.3, max(-0.3, off)) : off)) * 10) / 10
      }
      if w == bpDay, prevDrinks < 3, d.ill == 0, !away, rng.chance(0.92) {
        let bp = p.bloodPressure
        d.bloodPressure = (
          at(day, wake + 20 + rng.unit() * 60), Int(jsRound(bp.systolic + rng.normal(5))),
          Int(jsRound(bp.diastolic + rng.normal(4))), Int(jsRound(bp.pulse + rng.normal(4)))
        )
      }
      // The weight follows what was eaten against the real burn.
      let eaten = d.meals.reduce(0) { $0 + $1.items.reduce(0) { $0 + (per100[$1.key]?.kcal ?? 0) * $1.grams / 100 } } + drinksKcal
      let burn = d.restingKcal + d.activeKcal + p.burnOffset + Energy.tefShare * eaten
      kg += (eaten - burn) / Energy.kcalPerKg
      offPlan += eaten - burn - p.phases[phase].kcal
      days.append(d)
    }
    // Today: only what has happened by now.
    if var last = days.popLast() {
      func past(_ t: Double?) -> Double? { t.flatMap { $0 < nowMs ? $0 : nil } }
      last.meals = last.meals.filter { $0.at + 5 * 60_000 < nowMs }
      last.coffee = last.coffee.filter { $0 < nowMs }
      last.energy = last.energy.filter { $0 < nowMs }
      last.isToday = true
      last.pouches = last.pouches.filter { $0 < nowMs }
      last.cigarettes = last.cigarettes.filter { $0 < nowMs }
      last.dinnerDrinks = last.dinnerDrinks.filter { $0.at < nowMs }
      last.melatonin = past(last.melatonin)
      last.supplementsAm = nil
      last.supplementsPm = nil
      if let g = last.gym, g.start + Self.gymMinutes * 60_000 > nowMs { last.gym = nil }
      if let n = last.night, n.end > nowMs { last.night = nil }
      if last.wakeMs + 10 * 60_000 > nowMs { last.weighIn = nil }
      if let b = last.bloodPressure, b.at > nowMs { last.bloodPressure = nil }
      let share = min(1, max(0, (nowMs - last.wakeMs) / (16 * 3_600_000)))
      last.steps *= share
      // The gym's kcal only once the session is over, the rest by the hour.
      last.activeKcal = (last.activeKcal - last.gymKcal) * share + (last.gym != nil ? last.gymKcal : 0)
      days.append(last)
    }
  }
}
