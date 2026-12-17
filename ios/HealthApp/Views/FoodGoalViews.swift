// The calorie goal and Suggest a meal (step 4b):
// Food → Goals with how a day's goal is made (GoalBreakdown.swift: resting with digestion +
// the learned part + activity with its digestion = maintenance, minus
// what a deficit takes off or plus a surplus) above the
// targets, and Suggest a meal (what's left of today by bedtime, one
// suggestion at a time: Accept, Decline then New suggestion or Cancel, Edit
// before logging, the meal time, and how accurate the evening estimate has
// been).
import HealthCore
import HealthData
import SwiftUI

/// Food → Goals for a food day (today, or a past day from tapping Calories).
struct FoodGoalsView: View {
  let session: UserSession
  var first: FoodHome?
  let day: String

  var body: some View {
    FoodLive(session: session, first: first) { home in
      CardList {
        GoalBreakdown(home: home, day: min(day, home.today))
        TargetsForm(session: session, targets: home.targets, trendKg: home.trendKg)
      }
    }
    .navigationTitle("Goal")
  }
}

/// What a suggestion was made against,
/// kept with it when accepted.
struct SuggestPick: Hashable {
  let mealId: String?
  let kcalLeft: Double
  let proteinLeft: Double?
  let goalNow: Double
  let goalByBedtime: Double
  /// Expected evening activity (kcal) added to the goal.
  let expected: Double
  /// The fixed daily calories are the goal: no activity counted.
  let fixedGoal: Bool
  let estimate: SuggestionRecord.Estimate?

  /// The day's goal by bedtime and what's left to eat, from the evening estimate.
  init?(_ data: SuggestData, home: FoodHome, mealId: String? = nil) {
    let today = home.today
    let model = home.goal.model
    let so = home.goal.activeByDay[today]
    guard let now = Energy.dayGoal(model, activeKcal: so) else { return nil }
    var maintenance = false
    if case .maintenance = model { maintenance = true }
    var expected = 0.0
    var estimate: SuggestionRecord.Estimate?
    // dayGoal adds digestion to the expected activity too.
    if case .ok(let through, _, let bed, let raw, let correction, let exp, _) = data.model.estimate, maintenance {
      expected = exp
      let byBed = Energy.dayGoal(model, activeKcal: (so ?? 0) + exp)!.total
      estimate = .init(
        through: through, activeSoFar: data.activeSoFar, bedtimeMin: bed, raw: raw, correction: correction, goalByBedtime: byBed)
    }
    let byBed = Energy.dayGoal(model, activeKcal: (so ?? 0) + expected)!.total
    let eaten = home.days[today]?.totals ?? .zero
    self.mealId = mealId
    kcalLeft = byBed - eaten.kcal
    proteinLeft = home.targets.dailyProteinG.map { Double($0) - eaten.protein }
    goalNow = now.total
    goalByBedtime = byBed
    self.expected = expected
    fixedGoal = !maintenance
    self.estimate = estimate
  }

  func with(mealId: String?) -> SuggestPick {
    SuggestPick(mealId: mealId, kcalLeft: kcalLeft, proteinLeft: proteinLeft, goalNow: goalNow, goalByBedtime: goalByBedtime,
                expected: expected, fixedGoal: fixedGoal, estimate: estimate)
  }

  private init(
    mealId: String?, kcalLeft: Double, proteinLeft: Double?, goalNow: Double, goalByBedtime: Double, expected: Double,
    fixedGoal: Bool, estimate: SuggestionRecord.Estimate?
  ) {
    self.mealId = mealId
    self.kcalLeft = kcalLeft
    self.proteinLeft = proteinLeft
    self.goalNow = goalNow
    self.goalByBedtime = goalByBedtime
    self.expected = expected
    self.fixedGoal = fixedGoal
    self.estimate = estimate
  }

  /// The accepted meal with the estimate it used, kept with its log in one
  /// save (`logSuggestedMeal`, which adds the log's id).
  func accepted(home: FoodHome, name: String, items: [MealItemInput]) -> SuggestionRecord {
    let m = Nutrition.entryMacros(items.compactMap { i in home.food(i.food_id).map { .init(grams: i.grams, per100: $0.per100) } })
    return SuggestionRecord(
      day: home.today, accepted: true, mealId: mealId, entryId: nil, name: name,
      items: items.map { .init(foodId: $0.food_id, grams: $0.grams) }, kcal: m.kcal, protein: m.protein, kcalLeft: kcalLeft,
      proteinLeft: proteinLeft, estimate: estimate)
  }
}

/// Food → Suggest a meal.
struct SuggestSheet: View {
  let session: UserSession
  let home: FoodHome
  let close: () -> Void
  @State private var data: SuggestData?
  @State private var failed: String?
  /// Ranked once when the data arrives, so a refresh can't reshuffle the list.
  @State private var list: [Suggestion]?
  @State private var index = 0
  @State private var declined = false
  @State private var mealTime = FoodDay.defaultMealTime(nowMs: Date().timeIntervalSince1970 * 1000)
  @State private var path: [FoodRoute] = []
  @State private var error: String?
  @Environment(\.dayMarks) private var marks

  var body: some View {
    NavigationStack(path: $path) {
      CardList {
        if let error { Section { Text(error).foregroundStyle(.red) } }
        if let data, let ctx = SuggestPick(data, home: home), let list {
          left(ctx, data)
          current(ctx, list)
          AccuracyCard(model: data.model)
        } else if let failed {
          Text(failed).foregroundStyle(.red)
        } else {
          HStack {
            ProgressView()
            Text("Working it out…").foregroundStyle(.secondary)
          }
        }
      }
      .inlineTitle("Fill the rest of today")
      .closeButton(close)
      .navigationDestination(for: FoodRoute.self) { route in
        FoodRouteView(session: session, home: home, route: route, path: $path, done: close)
      }
    }
    .task {
      mealTime = FoodDay.defaultMealTime(nowMs: Date().timeIntervalSince1970 * 1000, openEnd: home.nightOn)
      do {
        let d = try await session.readouts.suggestData(today: home.today)
        data = d
        if let ctx = SuggestPick(d, home: home) { list = rank(d, ctx) }
      } catch {
        failed = "Couldn't work it out: \(error)"
      }
    }
  }

  private func rank(_ d: SuggestData, _ ctx: SuggestPick) -> [Suggestion] {
    let iso = Timestamp.iso(Date(timeIntervalSince1970: mealTime / 1000))
    return MealSuggest.suggest(
      SuggestInput(
        kcalLeft: ctx.kcalLeft, proteinLeft: ctx.proteinLeft ?? 0,
        meals: home.meals.filter { !$0.archived }.map { m in
          SuggestMeal(id: m.id, name: m.name, items: m.items.map { ($0.foodId, $0.grams) })
        },
        // Drinks, caffeine and supplements (Substances) aren't meal candidates.
        foods: home.foods.filter { !$0.archived && $0.substance == nil }.map {
          SuggestFood(id: $0.id, name: $0.title, unit: $0.unit, per100: $0.per100, portion: $0.defaultGrams ?? 100)
        },
        uses: d.uses, usualTime: d.usualTime, nowMin: FoodDay.foodDayMinutes(iso) ?? 0, declined: d.declined))
  }

  @ViewBuilder private func left(_ ctx: SuggestPick, _ d: SuggestData) -> some View {
    Section {
      VStack(alignment: .leading, spacing: 4) {
        Text("Left today").font(.sm).foregroundStyle(.secondary)
        (Text(ctx.kcalLeft > 0 ? "≈ \(Format.metric(ctx.kcalLeft)) kcal" : "Goal reached")
          + Text(
            ctx.proteinLeft.map { p in
              p > 0 ? ", \(Format.metric(p))–\(Format.metric(p + MealSuggest.proteinOver)) g protein" : ", protein met ✓"
            } ?? ""
          )
          .font(.base.weight(.semibold))
          .foregroundColor(.protein))
          .font(.lg.bold())
          .monospacedDigit()
        Text(
          ctx.expected > 0
            ? "Goal by bedtime \(Format.metric(ctx.goalByBedtime)) kcal, now \(Format.metric(ctx.goalNow))"
            : "Goal \(Format.metric(ctx.goalNow)) kcal"
        )
        .font(.xs)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        Text(estimateLine(ctx, d.model.estimate)).font(.xs).foregroundStyle(.secondary).monospacedDigit()
      }
    }
  }

  private func estimateLine(_ ctx: SuggestPick, _ est: EveningEstimate) -> String {
    if ctx.fixedGoal { return "Fixed daily goal: activity isn't counted." }
    switch est {
    case .unavailable(let reason): return reason
    case .ok(let through, let from, let bed, _, _, _, _):
      if ctx.expected > 0 {
        let oura = through.flatMap(Timestamp.parse).map { ", Oura data until \(Format.clock($0))" } ?? ", no Oura data yet today"
        return "+ ~\(Format.metric(ctx.expected)) kcal usual activity \(Format.minutesClock(from))–\(Format.minutesClock(720 + bed)) and its digestion\(oura)"
      }
      return "No more activity expected before your usual bedtime (\(Format.minutesClock(720 + bed)))."
    }
  }

  @ViewBuilder private func current(_ ctx: SuggestPick, _ list: [Suggestion]) -> some View {
    if index < list.count {
      let s = list[index]
      Section {
        HStack(alignment: .firstTextBaseline) {
          Text(s.name).font(.base.weight(.semibold)).lineLimit(1)
          Spacer()
          Text("\(index + 1) of \(list.count)").font(.xs).foregroundStyle(.secondary).monospacedDigit()
        }
        ForEach(s.items, id: \.foodId) { it in
          HStack(alignment: .firstTextBaseline) {
            Text(it.name).lineLimit(1)
            Spacer()
            Text("\(Format.amount(it.grams)) \(it.unit)")
            Text(it.usual == nil ? "added" : jsRound(it.usual!) != it.grams ? "was \(Format.amount(it.usual))" : "")
              .font(.xs)
              .foregroundStyle(.secondary)
          }
          .font(.sm)
          .monospacedDigit()
        }
        Text(Nutrition.macroLine(Macros(kcal: s.kcal, protein: s.protein, carbs: s.carbs, fat: s.fat, fiber: nil)))
          .font(.sm.weight(.semibold))
          .monospacedDigit()
        if !s.meets, let note = s.note {
          Text("Closest fit: \(note)").font(.sm).foregroundStyle(.orange)
        }
        MealTimeRow(ms: mealTime, day: home.today, openEnd: home.nightOn) { mealTime = $0 }
        if declined {
          Button("New suggestion") {
            declined = false
            index += 1
          }
          .fontWeight(.semibold)
          .disabled(index + 1 >= list.count)
          Button("Cancel", action: close)
        } else {
          HStack {
            Button { decline(s, ctx) } label: { Text("Decline").frame(maxWidth: .infinity) }
              .buttonStyle(.chip)
            Button { accept(s, ctx) } label: { Text("Accept").frame(maxWidth: .infinity) }
              .buttonStyle(.chipAccent)
          }
          Button("Edit before logging") {
            path.append(
              .compose(
                ComposeSpec(
                  title: "Suggested meal", name: s.name,
                  items: s.items.compactMap { i in home.food(i.foodId).map { ComposerItem(food: $0, grams: i.grams) } },
                  mode: .suggestion(ctx.with(mealId: s.mealId)))))
          }
          .frame(maxWidth: .infinity)
        }
      }
    } else {
      Section {
        Text(
          ctx.kcalLeft <= 0
            ? "Nothing left to fill today."
            : list.isEmpty ? "Nothing you've saved fits under \(Format.metric(ctx.kcalLeft)) kcal." : "No more suggestions that fit."
        )
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
      }
    }
  }

  private func items(_ s: Suggestion) -> [MealItemInput] { s.items.map { MealItemInput(foodId: $0.foodId, grams: $0.grams) } }

  private func accept(_ s: Suggestion, _ ctx: SuggestPick) {
    let items = items(s)
    marks.ask(day: home.today, .foodEntry(substances: s.items.map { home.food($0.foodId)?.substance })) {
      let saved = act { db in
        try db.logSuggestedMeal(
          day: home.today, name: s.name, mealId: s.mealId, items: items, chosenTime: Date(timeIntervalSince1970: mealTime / 1000),
          nights: home.nights, suggestion: ctx.with(mealId: s.mealId).accepted(home: home, name: s.name, items: items))
      }
      // A failed log keeps the sheet with its red line.
      if saved { close() }
    }
  }

  private func decline(_ s: Suggestion, _ ctx: SuggestPick) {
    act { db in
      try db.recordSuggestion(
        SuggestionRecord(
          day: home.today, accepted: false, mealId: s.mealId, entryId: nil, name: s.name,
          items: s.items.map { .init(foodId: $0.foodId, grams: $0.grams) }, kcal: s.kcal, protein: s.protein, kcalLeft: ctx.kcalLeft,
          proteinLeft: ctx.proteinLeft, estimate: nil))
    }
    declined = true
  }

  @discardableResult
  private func act(_ change: (LocalDatabase) throws -> Void) -> Bool {
    do {
      try session.write(change)
      error = nil
      return true
    } catch {
      self.error = "Couldn't save on this phone: \(error)"
      return false
    }
  }
}

/// How the evening estimate has done against Oura, with the evenings behind it.
struct AccuracyCard: View {
  let model: EveningModel
  @State private var open = false

  var body: some View {
    let a = model.accuracy
    let n = a.backtested + a.live
    Section {
      Button {
        if !model.checks.isEmpty { Motion.toggle($open) }
      } label: {
        VStack(alignment: .leading, spacing: 4) {
          HStack {
            Text("Estimate accuracy").fontWeight(.medium)
            Spacer()
            if !model.checks.isEmpty {
              Text("History").font(.sm).foregroundStyle(.secondary)
              Chevron(open: open)
            }
          }
          Text(
            n > 0 && a.typicalMiss != nil
              ? "Checked on \(n) evenings (\(a.backtested) backtested, \(a.live) live), typical miss vs Oura's final count ±\(Format.metric(a.typicalMiss)) kcal"
              : "No evenings checked yet."
          )
          .font(.sm)
          .foregroundStyle(.secondary)
          .monospacedDigit()
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      if open {
        ForEach(model.checks, id: \.day) { c in
          HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
              Text("\(Format.dayLabel(c.day)) ") + Text(c.kind).font(.xs).foregroundColor(.secondary)
              Text("\(Format.minutesClock(c.from))–\(Format.minutesClock(c.bedtime))").font(.xs).foregroundStyle(.secondary)
            }
            Spacer()
            if c.flags.isEmpty {
              Text("est. \(Format.metric(c.predicted)) → Oura \(Format.metric(c.actual)) ")
                + Text("(\(Format.signed(c.miss, 0)))").foregroundColor(.secondary)
            } else {
              Text("Left out: \(c.flags.joined(separator: ", "))").foregroundStyle(.secondary)
            }
          }
          .font(.sm)
          .monospacedDigit()
        }
        if let e = model.split.error {
          Text(
            "Oura's daily active kcal rebuilt from its minute data: typical miss \(Format.metric(e * 100)) % over \(model.split.days) days (\(model.split.rule == .all ? "all minutes above resting" : "low, medium and high activity minutes"))."
          )
          .font(.xs)
          .foregroundStyle(.secondary)
        }
      }
    }
  }
}
