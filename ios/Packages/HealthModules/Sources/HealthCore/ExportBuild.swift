// buildExport and exportInputs: the export document, its keys in a fixed
// order (an optional key is left out exactly where the fixtures leave it
// out).
import Foundation

extension Export {
  static func valuesJSON(_ v: ExportDoc.Values) -> [(String, JSONValue)] {
    [
      ("kcal", .number(v.kcal)), ("protein_g", .number(v.protein)), ("carbs_g", .number(v.carbs)), ("fat_g", .number(v.fat)),
      ("fiber_g", .num(v.fiber)), ("micros", .object(v.micros.map { ($0.0, .number($0.1)) })),
    ]
  }

  public static func build(_ entries: [ExportEntry], _ o: ExportInput) -> ExportDoc {
    let tz = o.timeZone
    let ouraByDay = Dictionary(o.oura.map { ($0.day, $0) }, uniquingKeysWith: { _, b in b })
    let min = { (s: Double?) in s.map { jsRound($0 / 60) } }
    // Bedtimes and inputs by the clock alone; meals by their own food day (`minutes` below).
    let clockOf = { (iso: String?) in iso.map { hhmm(FoodDay.foodDayMinutes($0, timeZone: tz) ?? .nan) } }

    var byDay: [String: [ExportEntry]] = [:]
    for e in entries where e.day >= o.from && e.day <= o.to { byDay[e.day, default: []].append(e) }
    let foodMarked = DayMarks.foodDays(o.dayMarks)

    var days: [ExportDoc.Day] = []
    var daysJSON: [JSONValue] = []
    var dayTotals: [Sum] = []
    for date in byDay.keys.sorted() {
      let list = byDay[date]!
      let minutes = { (iso: String) in FoodDay.foodDayMinutes(iso, day: date, timeZone: tz) ?? .nan }
      let sorted = jsSort(list) { a, b in
        if let x = a.eatenAt, let y = b.eatenAt { return minutes(x) - minutes(y) }
        return a.createdAt < b.createdAt ? -1 : a.createdAt > b.createdAt ? 1 : 0
      }
      var meals: [ExportDoc.Meal] = []
      var mealsJSON: [JSONValue] = []
      var mealSums: [Sum] = []
      for e in sorted {
        let parts = e.items.map(itemNutrients)
        let total = sumValues(parts)
        mealSums.append(total)
        let time = e.eatenAt.map { hhmm(minutes($0)) }
        var ingredients: [ExportDoc.Ingredient] = []
        var ingJSON: [JSONValue] = []
        for (k, i) in e.items.enumerated() {
          let v = values(parts[k].m, parts[k].micros)
          ingredients.append(.init(name: i.name, amount: r2(i.grams), unit: i.unit, values: v))
          var fields: [(String, JSONValue)] = [("name", .string(i.name))]
          if let brand = i.brand { fields.append(("brand", .string(brand))) }
          fields += [("amount", .number(r2(i.grams))), ("unit", .string(i.unit))]
          fields += valuesJSON(v)
          fields.append(("per_100", .object(valuesJSON(values(Nutrition.itemMacros(i.per100, grams: 100), i.micros100)))))
          if let abv = i.abv { fields += [("abv", .number(abv)), ("alcohol_g", .number(r2(Alcohol.itemAlcoholG(alcoholItem(i)))))] }
          if let s = i.substance, !s.isEmpty { fields.append(("substance", .string(s))) }
          ingJSON.append(.object(fields))
        }
        let tv = values(total.m, total.micros)
        meals.append(.init(name: e.name, time: time, totals: tv, ingredients: ingredients))
        let tags = e.items.map { MealTagItem(abv: $0.abv, substance: $0.substance) }
        var fields: [(String, JSONValue)] = [
          ("name", .string(e.name)), ("time", .str(time)), ("from_saved_meal", .bool(e.fromSavedMeal)),
          ("totals", .object(valuesJSON(tv))), ("ingredients", .array(ingJSON)),
        ]
        if !e.items.isEmpty && e.items.allSatisfy({ $0.abv != nil }) { fields.append(("drink", .bool(true))) }
        if Nutrition.isNonMealEntry(tags) { fields.append(("not_meal", .bool(true))) }
        if let r = e.routine, !r.isEmpty { fields.append(("routine", .string(r))) }
        mealsJSON.append(.object(fields))
      }
      let day = sumValues(mealSums)
      let counted = !foodMarked.contains(date)
      if counted { dayTotals.append(day) }
      // Meal times come from meals only; drinks, energy drinks and supplement foods aren't meals.
      let mealList = list.filter { e in !Nutrition.isNonMealEntry(e.items.map { MealTagItem(abv: $0.abv, substance: $0.substance) }) }
      let mins = mealList.compactMap(\.eatenAt).map(minutes)
      let win = mins.isEmpty ? nil : (first: mins.min()!, last: mins.max()!)
      let items = list.flatMap(\.items)
      let alcoholG = items.reduce(0) { $0 + Alcohol.itemAlcoholG(alcoholItem($1)) }
      let lastMeal = Nutrition.lastMealAt(mealList.map(\.eatenAt), minutes: minutes)
      var activity: [(String, JSONValue)]?
      if let s = ouraByDay[date] {
        activity = [("source", .string("oura")), ("steps", .num(s.steps)), ("active_kcal", .num(s.activeKcal)), ("activity_score", .num(s.activityScore))]
      }
      let next = FoodDay.addDays(date, 1)
      var extra: [(String, JSONValue)] = []
      if let after = o.nightInputs[date] {
        extra = [("marked", .bool(after.marked)), ("inputs", .object(inputsJSON(after, clockOf)))]
      }
      var night: [(String, JSONValue)]?
      if let n = ouraByDay[next], n.bedtimeStart != nil || n.sleepScore != nil {
        night = [
          ("wake_day", .string(n.day)), ("source", .string("oura")), ("hrv_kind", .string("rmssd")), ("sleep_score", .num(n.sleepScore)),
          ("readiness_score", .num(n.readiness)), ("hrv_avg_ms", .num(n.hrvAvg)), ("lowest_hr_bpm", .num(n.lowestHr)),
          ("total_sleep_min", .num(min(n.totalSleepS))), ("deep_sleep_min", .num(min(n.deepS))), ("rem_sleep_min", .num(min(n.remS))),
          ("efficiency", .num(n.efficiency)), ("bedtime_start", .str(clockOf(n.bedtimeStart))),
          ("bedtime_end", .str(clockOf(n.bedtimeEnd))),
          ("last_meal_to_bed_min", .num(Today.mealToBedMinutes(lastMeal, n.bedtimeStart))),
        ] + extra
      }
      let covered = items.filter { Micros.covered($0.micros100, substance: $0.substance) }.count
      let dv = values(day.m, day.micros)
      let d = ExportDoc.Day(
        date: date, weekday: weekday(date), firstMeal: win.map { hhmm($0.first) }, lastMeal: win.map { hhmm($0.last) },
        eatingWindowMin: win.map { $0.last - $0.first }, totals: dv, meals: meals)
      if counted { days.append(d) }
      var fields: [(String, JSONValue)] = [
        ("date", .string(date)), ("weekday", .string(d.weekday)), ("first_meal", .str(d.firstMeal)), ("last_meal", .str(d.lastMeal)),
        ("eating_window_min", .num(d.eatingWindowMin)),
        ("timed_meals", .number(Double(mealList.filter { $0.eatenAt != nil }.count))),
        ("micros_coverage", .string("\(covered)/\(items.count)")), ("totals", .object(valuesJSON(dv))),
      ]
      if !counted { fields.append(("food_not_logged", .bool(true))) }
      if alcoholG > 0 { fields.append(("alcohol_g", .number(r2(alcoholG)))) }
      fields.append(("meals", .array(mealsJSON)))
      if let activity { fields.append(("activity", .object(activity))) }
      if let night { fields.append(("night_after", .object(night))) }
      daysJSON.append(.object(fields))
    }

    let all = sumValues(dayTotals)
    let n = Double(Swift.max(1, days.count))
    let avgMicros = all.micros.map { Micro(key: $0.key, name: $0.name, unit: $0.unit, amount: $0.amount / n) }
    let avg = Macros(
      kcal: all.m.kcal / n, protein: all.m.protein / n, carbs: all.m.carbs / n, fat: all.m.fat / n, fiber: all.m.fiber.map { $0 / n })
    let avgValues = values(avg, avgMicros)

    var doc: [(String, JSONValue)] = [
      ("format", .string(format)), ("generated_at", .string(isoString(ms: epochMs(o.generatedAt)))),
      ("time_zone", .string(o.timeZone.identifier)),
      (
        "range",
        .object([
          ("from", .string(o.from)), ("to", .string(o.to)), ("days", .number(Double(WeightTrend.daysBetween(o.from, o.to) + 1))),
        ])
      ),
      ("notes", .array((notes(caffeineHalfLifeH: o.caffeineHalfLifeH) + (o.dayMarks.isEmpty ? [] : [dayMarksNote])).map(JSONValue.string))),
      (
        "targets",
        .object([
          ("daily_kcal", .num(o.targets.dailyKcal)), ("weekly_kcal", .num(o.targets.weeklyKcal)),
          ("daily_protein_g", .num(o.targets.dailyProteinG)), ("deficit_kcal", .number(o.targets.deficitKcal)),
        ])
      ),
      (
        "summary",
        .object([
          ("days_logged", .number(Double(days.count))), ("totals", .object(valuesJSON(values(all.m, all.micros)))),
          ("avg_per_logged_day", .object(valuesJSON(avgValues))),
        ])
      ),
      ("days", .array(daysJSON)),
    ]
    if let intake = o.intake {
      doc.append(("intake", .array(intake.map(intakeJSON))))
    }
    if let nightsOut = o.nightsOut {
      doc.append(
        (
          "nights_out",
          .array(
            nightsOut.map {
              .object([
                ("day", .string($0.day)), ("started_at", .string($0.startedAt)), ("ended_at", .str($0.endedAt)),
                ("end_source", .str($0.endSource)), ("no_sleep", .bool($0.noSleep)),
              ])
            })
        ))
    }
    if !o.foodDayMarks.isEmpty {
      doc.append(
        ("food_day_marks", .array(o.foodDayMarks.map { .object([("day", .string($0.day)), ("status", .string($0.status.rawValue))]) })))
    }
    if !o.dayMarks.isEmpty {
      doc.append(
        (
          "day_marks",
          .array(
            o.dayMarks.map {
              .object([("day", .string($0.day)), ("food", .bool($0.food)), ("substances", .bool($0.substances))])
            })
        ))
    }
    return ExportDoc(daysLogged: days.count, avgKcal: avgValues.kcal, days: days, json: .object(doc))
  }

  static func intakeJSON(_ e: ExportIntakeEntry) -> JSONValue {
    let log = IntakeLog(substance: e.substance, dose: e.dose, content: e.content, takenAt: e.takenAt)
    let strength = e.strength.flatMap { s in e.strengthUnit.flatMap { $0.isEmpty ? nil : "\(jsString(s)) \($0)" } }
    let content = e.content.map { Micro(key: $0.key, name: $0.name, unit: $0.unit, amount: $0.amount * e.dose) }
    return .object([
      ("taken_at", .string(e.takenAt)), ("substance", .string(e.substance)), ("name", .string(e.name)), ("dose", .number(e.dose)),
      ("unit", .string(e.unit)), ("caffeine_mg", .num(Intake.amount(log, "caffeine"))),
      ("nicotine_mg", .num(Intake.amount(log, "nicotine"))), ("strength", .str(strength)),
      ("content", .object(microPairs(content).map { ($0.0, .number($0.1)) })), ("routine", .str(e.routine)),
    ])
  }

  /// A night's inputs in the export's shape: rounded, local times, zero when nothing was logged.
  static func inputsJSON(_ n: ExportNightAfter, _ clockOf: (String?) -> String?) -> [(String, JSONValue)] {
    let a = n.inputs.alcohol
    let nic = n.inputs.nicotine
    let c = n.inputs.caffeine
    let round = { (x: Double?) in x.map(jsRound) }
    return [
      ("sleep_onset", .str(clockOf(n.sleepOnset))), ("alcohol_g", .number(a.map { r2($0.grams) } ?? 0)),
      ("drinks", .number(a?.drinks ?? 0)), ("standard_drinks", .number(a.map { r2($0.standardDrinks) } ?? 0)),
      ("avg_abv", .num(a.map { r2($0.avgAbv) })), ("spirits_share", .num(a.map { r2($0.spiritsShare) })),
      ("drinking_start", .str(a.flatMap { clockOf($0.start) })), ("last_drink", .str(a.flatMap { clockOf($0.lastAt) })),
      ("drinking_min", .num(a.map { jsRound($0.durationMin) })), ("pace_g_per_h", .num(a.map { r1($0.paceGPerHour) })),
      ("last_drink_to_sleep_min", .num(round(a?.lastToSleepMin))), ("est_bac_at_sleep_onset_permille", .num(a?.bac.map(r2))),
      ("est_alcohol_during_sleep_permille_h", .num(a?.sleepLoad.map(r2))), ("est_hours_asleep_with_alcohol", .num(a?.sleepHours.map(r1))),
      ("nicotine_units", .number(nic?.units ?? 0)), ("nicotine_mg", .num(nic?.mg.map(r1))),
      ("last_nicotine_to_sleep_min", .num(round(nic?.lastToSleepMin))), ("caffeine_mg", .number(c.map { jsRound($0.mg) } ?? 0)),
      ("caffeine_after_15_mg", .number(c.map { jsRound($0.after15Mg) } ?? 0)),
      ("caffeine_left_at_sleep_onset_mg", .num(round(c?.leftAtOnsetMg))),
      (
        "items",
        .array(
          n.inputs.items.map { i in
            .object([
              ("name", .string(i.name)), ("doses", .number(r2(i.doses))),
              ("strength", .str(i.strength.map { "\(jsString($0.amount)) \($0.unit)" })), ("last_taken", .str(clockOf(i.lastAt))),
              ("last_to_sleep_min", .num(round(i.lastToSleepMin))),
            ])
          })
      ),
    ]
  }

  /// Only in a range with a marked day, so a range without marks reads as before.
  static let dayMarksNote =
    "day_marks = days you marked not logged: food (that day's meals are listed with food_not_logged and left out of days_logged, totals and avg_per_logged_day, as an unlogged day) and substances (the night after it is unknown for substances, not a night without them)."

  static func notes(caffeineHalfLifeH: Double) -> [String] {
    let dayStart = Format.minutesClock(ActivityMinutes.dayStart)
    let n0 = { (x: Double) in Format.num(x, 0) }, n2 = { (x: Double) in Format.num(x, 2) }
    return [
    "Values are absolute for the amount eaten; per_100 holds the label values per 100 g or 100 ml.",
    "Amounts are in g or ml as given by `unit`.",
    "Micronutrient keys end in their unit (mg, ug = micrograms, g). A missing key means not recorded, not zero; micros_coverage shows how many ingredients had micronutrient data.",
    "fiber_g is null when no ingredient had fiber on its label.",
    "A food day runs \(dayStart)–\(dayStart) local time; meal times are rounded to 30 minutes and null when the meal was logged afterwards.",
    "avg_per_logged_day averages over days with at least one entry (unlogged days are unknown, not zero). Totals are food only; supplements from the intake log are listed under intake, never counted twice.",
    "activity = that day's activity from Oura, whose activity day also runs \(dayStart)–\(dayStart); night_after = Oura's sleep for the night following the food day, dated by its wake-up day, with bedtimes as local HH:MM and last_meal_to_bed_min from the last timed meal.",
    "Drinks are logged like food (their kcal are in the totals) with abv and alcohol_g; a meal marked drink holds only drinks. An ingredient's substance says it's a Substances food: alcohol, caffeine (an energy drink) or supplement (fish oil, typed per dose). A meal marked not_meal holds only such foods: its calories and nutrients are in the totals, but it isn't counted in meal times. routine = ticked on the AM, PM or Daily supplement list. During a night out (nights_out) the food day runs on past \(dayStart) until the night ends.",
    "intake = the calorie-free intake log: caffeine and nicotine, with their mg when the product says (null = unknown, e.g. a vape), and supplements (medicines included) with content = dose × what one dose contains, keys as in the meals' micros (empty when the name isn't a known nutrient and no label was added); routine = the AM, PM or Daily list it was ticked on, null = as needed. Anything with calories is in the meals.",
    "night_after.inputs = what was had before that sleep: its waking day (from the previous sleep onset, at most \(n0(NightSummaries.wakingHours)) h) plus the night out it ended. est_bac_at_sleep_onset_permille is a rough Widmark estimate for comparing nights only; est_alcohol_during_sleep_permille_h is the same curve's area over the first \(n0(AlcoholSleep.windowHours)) h of sleep, and est_hours_asleep_with_alcohol the hours at \(n2(AlcoholSleep.hoursFromPermille)) ‰ or more in them (both at \(n2(Bac.eliminationPerHour)) ‰ an hour). caffeine_left_at_sleep_onset_mg uses your caffeine half-life, \(Format.kg(caffeineHalfLifeH)) h (Settings → Substances), over the \(n0(CaffeineClearance.windowHours)) h before onset. items = supplements and medicines taken in that waking day (doses: an intake entry's doses, or a supplement food's amount in doses), with the last dose's time and minutes to sleep onset. night_after.marked = at least \(n0(Marks.alcoholG)) g of alcohol in the \(n0(Marks.alcoholHours)) h before sleep onset, nicotine within its product's hours before (\(n0(Marks.nicotineHours)) h by default), caffeine left at sleep onset at the caffeine night level or more, or an item set to affect sleep (a stimulant or a sleep aid) taken late; such nights are left out of the normals unless that substance was late on more than 1 in \(n0(1 / Marks.frequentShare)) of the \(LateDoses.patternNights) nights with recorded sleep before.",
    "food_day_marks = days with 0–\(n0(Nutrition.fastingMaxKcal)) kcal and no meal that you answered: fasted (the app counts it as a logged day with its real kcal, 0 included) or not_logged (unknown, as any unlogged day). A fasted day with no entries isn't in days.",
    ]
  }
}
