// The iPhone's learned maintenance (2026-11-18): digestion from what was
// eaten (a fasting day has almost none), every 4-week check inside the last
// 180 days, the weeks still needed, and the goal with its own digestion.
import Foundation
import HealthCore
import Testing

private let today = "2026-11-18"  // a Wednesday
private let profile = ProfileBasics(sex: .male, heightCm: 180, birthDate: "1990-01-01")

/// `days` days up to yesterday of 500 kcal activity and 2 600 kcal eaten (0
/// on Wednesdays when `fasting`), the weight following what was really
/// burned: resting + activity + `learned` + 10 % of what was eaten.
private func world(days: Int, fasting: Bool, learned: Double = 0)
  -> (intake: [String: Double], trend: [TrendPoint], activity: [DayActivity])
{
  var intake: [String: Double] = [:]
  var trend: [TrendPoint] = []
  var activity: [DayActivity] = []
  var kg = 80.0
  for i in stride(from: days, through: 1, by: -1) {
    let day = FoodDay.addDays(today, -i)
    let wednesday = FoodDay.addDays(FoodDay.weekStart(day), 2) == day
    let eaten: Double = fasting && wednesday ? 0 : 2600
    let resting = Energy.mifflinStJeor(sex: .male, kg: kg, heightCm: 180, age: Double(Energy.ageOn("1990-01-01", day)))
    let burned = resting + 500 + learned + Energy.tefShare * eaten
    kg += (eaten - burned) / Energy.kcalPerKg
    intake[day] = eaten
    trend.append(TrendPoint(date: day, kg: kg, trend: kg))
    activity.append(DayActivity(day: day, source: .oura, steps: 8000, activeKcal: 500, restingKcal: nil, asOf: nil))
  }
  return (intake, trend, activity)
}

private func learn(_ w: (intake: [String: Double], trend: [TrendPoint], activity: [DayActivity]), phone: Bool) -> Maintenance? {
  Energy.estimateMaintenance(
    today: today, intakeByDay: w.intake, trend: w.trend, activity: w.activity, profile: profile,
    learnDays: phone ? Energy.learnDays : nil, digestionFromEaten: phone)
}

@Suite struct MaintenanceLearningTests {
  @Test func fastingDaysDontPullTheLearnedPartDownOnThePhone() throws {
    let plain = try #require(learn(world(days: 200, fasting: false), phone: true))
    let fasting = try #require(learn(world(days: 200, fasting: true), phone: true))
    let phoneShift = fasting.correction - plain.correction
    // The fixtures' 10 % of the burn counts digestion on a fast, so it learns
    // too low: about 10 % of 4 fasts' 2 600 kcal over 28 days (37), less
    // what the filter holds back. (Both shifts also carry the same small
    // edge effect: the weight change spans 27 of the 28 days.)
    let webPlain = try #require(learn(world(days: 200, fasting: false), phone: false))
    let webFasting = try #require(learn(world(days: 200, fasting: true), phone: false))
    let webShift = webFasting.correction - webPlain.correction
    #expect(phoneShift > -5)
    #expect(phoneShift - webShift > 25)
  }

  @Test func theLearnedPartFindsWhatTheFormulaMisses() throws {
    let m = try #require(learn(world(days: 200, fasting: true, learned: 150), phone: true))
    #expect(abs(m.correction - 150) < 30)
    #expect(m.weeksToLearn == nil)
  }

  @Test func everyCheckInsideTheLast180DaysCounts() throws {
    let w = world(days: 200, fasting: false)
    let phone = try #require(learn(w, phone: true))
    let web = try #require(learn(w, phone: false))
    #expect(web.updates == Energy.updateWeeks)
    // Sundays whose 4 weeks fit in 180 days: 22 here.
    #expect(phone.updates == 22)
  }

  @Test func withoutActivityIsRestingItsDigestionAndTheLearnedPart() throws {
    let m = try #require(learn(world(days: 200, fasting: false, learned: 100), phone: true))
    #expect(abs(m.withoutActivity - Energy.withTef(m.resting.kcal + m.correction)) < 1e-9)
    #expect(abs(m.kcal - m.withoutActivity - Energy.withTef(m.typicalActive!.kcal)) < 1e-6)
  }

  @Test func weeksToLearnCountsTheChecksStillMissing() {
    // Nothing logged: a check wholly from today on, 5 Sundays away.
    #expect(Energy.weeksToLearn(today: today, intakeByDay: [:], trend: []) == 5)
    // 20 days logged and a weigh-in before them: this Sunday's check.
    let w = world(days: 30, fasting: false)
    let last20 = w.intake.filter { $0.key >= FoodDay.addDays(today, -20) }
    #expect(Energy.weeksToLearn(today: today, intakeByDay: last20, trend: w.trend) == 1)
    // 10 days logged: 10 more by a later Sunday.
    let last10 = w.intake.filter { $0.key >= FoodDay.addDays(today, -10) }
    #expect(Energy.weeksToLearn(today: today, intakeByDay: last10, trend: w.trend) == 2)
    // Before any learning the phone says how long. Weighed only for 10 days:
    // the first check whose 4 weeks start after the first weigh-in.
    let early = learn(world(days: 10, fasting: false), phone: true)
    #expect(early?.updates == 0 && early?.weeksToLearn == 3)
  }

  @Test func theGoalCountsTheDigestionOfWhatItSaysToEat() throws {
    let model = GoalModel.maintenance(resting: 1800, correction: 100, deficit: 300, ofGoal: true)
    let g = try #require(Energy.dayGoal(model, activeKcal: 500))
    // Eating the goal: burn = 1 800 + 500 + 100 + 10 % of the goal = goal + 300.
    let exact = (1800 + 500 + 100 - 300) / 0.9
    #expect(abs(g.total - exact) <= 5)
    #expect(g.total == g.baseline + g.activity - g.deficit)
    // The snapshot's parts add up to the baseline.
    let s = try #require(
      Energy.goalSnapshot(day: today, model: model, restingFrom: "profile", activity: (500, "oura"), proteinG: nil))
    #expect(s.resting_kcal! + s.digestion_kcal! + s.adjustment_kcal! == s.baseline_kcal)
    // A fast that day: no digestion.
    #expect(Energy.dayBurn(model, activeKcal: 500, eaten: 0) == 2400)
    #expect(Energy.dayBurn(.maintenance(resting: 1800, correction: 100, deficit: 300), activeKcal: 500, eaten: 0) == nil)
  }

  @Test func weeksWithoutTheRingDontTeachItActivity() throws {
    let w = world(days: 200, fasting: false)
    let full = try #require(learn(w, phone: true))
    // No ring data for the oldest 100 days: those checks are skipped, not
    // read as a day with no activity (which would learn about +500).
    let cut = FoodDay.addDays(today, -100)
    let late = try #require(
      learn((w.intake, w.trend, w.activity.filter { $0.day >= cut }), phone: true))
    #expect(abs(late.correction - full.correction) < 30)
    #expect(late.updates < full.updates)
    // A worn-off day reads 0: it counts as no data too.
    let zeros = w.activity.map { a in
      a.day < cut ? DayActivity(day: a.day, source: .oura, steps: 0, activeKcal: 0, restingKcal: nil, asOf: nil) : a
    }
    let off = try #require(learn((w.intake, w.trend, zeros), phone: true))
    #expect(abs(off.correction - full.correction) < 30)
  }

  @Test func plusMinusIsForTheNumberShown() throws {
    let w = world(days: 200, fasting: false)
    let phone = try #require(learn(w, phone: true))
    // The same filter steps (the phone's checks and its 200 kcal intake
    // error since 2026-12-07) without digestion from what was eaten: the
    // phone's number divides the learned part by 0,9, so its ± too.
    let plain = try #require(
      Energy.estimateMaintenance(
        today: today, intakeByDay: w.intake, trend: w.trend, activity: w.activity, profile: profile,
        learnDays: Energy.learnDays, digestionFromEaten: false))
    #expect(phone.updates == plain.updates)
    #expect(abs(phone.uncertainty - plain.uncertainty / 0.9) < 1e-9)
  }

  @Test func goalRowsAddUpAndRestingMatchesInsights() throws {
    let m = try #require(learn(world(days: 200, fasting: false, learned: 100), phone: true))
    let model = try #require(Energy.goalModel(m, fixedDailyKcal: nil, deficit: 300))
    for active in [500.0, 0, 1234] {
      let g = try #require(Energy.dayGoal(model, activeKcal: active))
      let r = Energy.goalRows(g, m)
      #expect(r.resting + r.learned + r.activity == r.maintenance)
      #expect(r.maintenance - r.eatLess == g.total)
      #expect(r.eatLess == 333)
      if active > 0 {
        #expect(r.resting == jsRound(m.withoutActivity) - r.learned)
        #expect(abs(r.activity - active / 0.9) <= 6)
      } else {
        #expect(r.activity == 0)
        #expect(abs(r.resting - (jsRound(m.withoutActivity) - r.learned)) <= 6)
      }
    }
    // A surplus: eat more than maintenance by the surplus ÷ 0,9.
    let surplus = try #require(Energy.goalModel(m, fixedDailyKcal: nil, deficit: -200))
    let gs = try #require(Energy.dayGoal(surplus, activeKcal: 500))
    #expect(Energy.goalRows(gs, m).eatLess == -222)
  }

  /// Audit 2026-12-07, 1: a logged day's intake error 200 kcal on the phone
  /// (the web's 300 for the fixtures). Hand-worked in docs/decisions.md
  /// "food-gym step C": 28 logged days, span 27, 28 weigh-ins, α 0.1 give a
  /// measurement SD of 119.48 (300: 146.35) and a steady-state gain of
  /// 0.340 (300: 0.288).
  @Test func theIntakeErrorIs200OnThePhone() {
    let phone = Energy.measurementSd(loggedDays: 28, spanDays: 27, weighIns: 28)
    let web = Energy.measurementSd(loggedDays: 28, spanDays: 27, weighIns: 28, intakeDaySd: Energy.Kalman.webIntakeDaySd)
    #expect(abs(phone - 119.48) < 0.005)
    #expect(abs(web - 146.35) < 0.005)
    func steadyGain(_ sd: Double) -> Double {
      var p = Energy.Kalman.startSd * Energy.Kalman.startSd
      var gain = 0.0
      for _ in 0..<200 { (_, p, gain) = Energy.kalmanStep(x: 0, p: p, measured: (0, sd)) }
      return gain
    }
    #expect(abs(steadyGain(phone) - 0.340) < 0.0005)
    #expect(abs(steadyGain(web) - 0.288) < 0.0005)
  }

  /// Audit finding 10 (answer 3b): the learned part's row carries its own
  /// digestion. Resting 1 800, learned +90, no activity, no deficit: total
  /// (1 800 + 90) / 0,9 = 2 100; rows Resting 2 000 and Learned +100
  /// (before: 2 010 and +90), the same in Insights and Food → Goal.
  @Test func theLearnedRowCarriesItsOwnDigestion() throws {
    var m = try #require(learn(world(days: 200, fasting: false), phone: true))
    m.resting.kcal = 1800
    m.correction = 90
    m.withoutActivity = Energy.withTef(1800 + 90)
    #expect(jsRound(m.withoutActivity) == 2100)
    #expect(m.learnedRow == 100 && m.restingRow == 2000)
    let model = try #require(Energy.goalModel(m, fixedDailyKcal: nil, deficit: 0))
    let g = try #require(Energy.dayGoal(model, activeKcal: 0))
    let r = Energy.goalRows(g, m)
    #expect(r.maintenance == 2100 && r.resting == 2000 && r.learned == 100 && r.activity == 0)
    // Without digestion from what's eaten (the fixtures' rule): unchanged.
    m.digestionFromEaten = false
    #expect(m.learnedRow == 90 && m.restingRow == 2010)
  }
}
