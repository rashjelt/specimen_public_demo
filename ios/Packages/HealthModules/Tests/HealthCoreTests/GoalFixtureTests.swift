// Step 4b's fixed answers (ios/Fixtures/web-logic.json → goal): maintenance
// with the Kalman correction, the calorie goal and its snapshot, the device
// merge, Oura's half hours, gym calories, the night-out shift and the
// evening estimate for Suggest a meal.
import Foundation
import Testing

@testable import HealthCore

private struct File: Decodable {
  let goal: G
  static let shared: File = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url))
  }()
}

private func close(_ a: Double?, _ b: Double?, _ what: String = "") -> Bool {
  switch (a, b) {
  case (nil, nil): return true
  case (let x?, let y?): return abs(x - y) <= 1e-9 * max(1, abs(y))
  default: return false
  }
}

private struct JAct: Decodable {
  let day: String
  let source: String
  let steps, activeKcal, restingKcal: Double?
  let asOf: String?
  var act: DayActivity {
    DayActivity(
      day: day, source: Device(rawValue: source)!, steps: steps, activeKcal: activeKcal, restingKcal: restingKcal, asOf: asOf)
  }
  func same(_ a: DayActivity) -> Bool {
    a.day == day && a.source.rawValue == source && close(a.steps, steps) && close(a.activeKcal, activeKcal)
      && close(a.restingKcal, restingKcal) && a.asOf == asOf
  }
}

private struct JProfile: Decodable {
  let sex: String?
  let heightCm: Double?
  let birthDate: String?
  var basics: ProfileBasics { ProfileBasics(sex: sex.flatMap(Sex.init(rawValue:)), heightCm: heightCm, birthDate: birthDate) }
}

private struct JTdee: Decodable {
  let tdee, avgIntake, deltaKg: Double?
  let spanDays, loggedDays: Int?
  let coverage: Double?
  let confidence: String?
  let reason: String?
  func same(_ r: TdeeResult) -> Bool {
    switch r {
    case .reason(let s): return s == reason
    case .estimate(let e):
      return close(e.tdee, tdee) && close(e.avgIntake, avgIntake) && close(e.deltaKg, deltaKg) && e.spanDays == spanDays
        && e.loggedDays == loggedDays && close(e.coverage, coverage) && e.confidence == confidence
    }
  }
}

private struct JMaint: Decodable {
  struct Resting: Decodable { let kcal: Double; let from: String }
  struct Typical: Decodable { let kcal: Double; let days: Int; let source: String }
  struct Recent: Decodable { let day: String; let kcal: Double }
  let resting: Resting
  let typicalActive: Typical?
  let tef, correction, uncertainty, kcal: Double
  let updates: Int
  let measured: JTdee
  let recentDays: [Recent]
  func same(_ m: Maintenance) -> Bool {
    close(m.resting.kcal, resting.kcal) && m.resting.from == resting.from
      && close(m.typicalActive?.kcal, typicalActive?.kcal) && m.typicalActive?.days == typicalActive?.days
      && m.typicalActive?.source.rawValue == typicalActive?.source && close(m.tef, tef) && close(m.correction, correction)
      && close(m.uncertainty, uncertainty) && close(m.kcal, kcal) && m.updates == updates && measured.same(m.measured)
      && m.recentDays.map(\.day) == recentDays.map(\.day)
      && zip(m.recentDays, recentDays).allSatisfy { close($0.kcal, $1.kcal) }
  }
}

private struct JModel: Decodable {
  let kind: String
  let resting, correction, deficit, dailyKcal: Double?
  var model: GoalModel {
    kind == "fixed" ? .fixed(dailyKcal: dailyKcal!) : .maintenance(resting: resting!, correction: correction!, deficit: deficit!)
  }
}

private struct JGoal: Decodable { let baseline, activity, deficit, total: Double }

private struct JSnap: Decodable {
  let day, kind: String
  let total_kcal, baseline_kcal, activity_kcal, deficit_kcal: Double
  let resting_kcal, digestion_kcal, adjustment_kcal, protein_g: Double?
  let resting_from, activity_source: String?
}

private struct JActDay: Decodable {
  let day: String
  let activeKcal, totalKcal: Double?
  let rest, active: [Double]?
  let through: String?
  var d: ActivityDay { ActivityDay(day: day, activeKcal: activeKcal, totalKcal: totalKcal, rest: rest, active: active, through: through) }
}

private struct JSplit: Decodable { let rule: String; let error: Double?; let days: Int }

/// The fixture's height, age, sex and volume fed Lytle's formula, gone since
/// 2026-12-07 (G1–G4): only the weight is read, and its sessions have no sets.
private struct JBody: Decodable {
  let kg: Double
  var body: GymBody { GymBody(kg: kg) }
}
private struct JSession: Decodable {
  let start, end: String
  var s: GymSession { GymSession(start: start, end: end) }
}
private struct JStretch: Decodable { let start, end: String; let met: Double }
private struct JGymDay: Decodable {
  let day: String
  let activeKcal, kcalPerMetMin, usual: Double
  let halfHourKcal: [Double]?
  let stretches: [JStretch]
  var d: GymDay {
    GymDay(
      day: day, activeKcal: activeKcal, kcalPerMetMin: kcalPerMetMin, halfHourKcal: halfHourKcal,
      stretches: stretches.map { FlatStretch(start: $0.start, end: $0.end, met: $0.met) }, usual: usual)
  }
}
private struct JGymOut: Decodable {
  struct W: Decodable { let start, end: String }
  let activeKcal, gymKcal: Double
  let watchKcal: Double?
  let sessions: [W]
}

private struct JCheck: Decodable {
  let day, kind: String
  let from, bedtime, predicted, raw, actual, miss: Double
  let flags: [String]
}
private struct JEveningOut: Decodable {
  struct LastMeal: Decodable { let min: Double; let days: Int }
  struct Est: Decodable {
    let ok: Bool
    let reason, through: String?
    let from, bed, raw, correction, expected: Double?
    let evenings: Int?
  }
  struct Acc: Decodable { let backtested, live: Int; let typicalMiss, bias: Double? }
  let split: JSplit
  let lastMeal: LastMeal
  let estimate: Est
  let checks: [JCheck]
  let accuracy: Acc
  func same(_ m: EveningModel) -> Bool {
    let estOk: Bool
    switch m.estimate {
    case .unavailable(let r): estOk = !estimate.ok && r == estimate.reason
    case .ok(let through, let from, let bed, let raw, let correction, let expected, let evenings):
      estOk =
        estimate.ok && through == estimate.through && close(from, estimate.from) && close(bed, estimate.bed)
        && close(raw, estimate.raw) && close(correction, estimate.correction) && expected == estimate.expected
        && evenings == estimate.evenings
    }
    let checksOk =
      m.checks.count == checks.count
      && zip(m.checks, checks).allSatisfy { a, b in
        a.day == b.day && a.kind == b.kind && close(a.from, b.from) && close(a.bedtime, b.bedtime)
          && close(a.predicted, b.predicted) && close(a.raw, b.raw) && close(a.actual, b.actual) && close(a.miss, b.miss)
          // The web's "alcohol or nicotine" was reworded when supplements could mark a night (2026-11-21).
          && a.flags == b.flags.map { $0 == "alcohol or nicotine" ? "alcohol, nicotine or other substance that affects sleep" : $0 }
      }
    return estOk && checksOk && m.split.rule.rawValue == split.rule && close(m.split.error, split.error)
      && m.split.days == split.days && close(m.lastMeal.min, lastMeal.min) && m.lastMeal.days == lastMeal.days
      && m.accuracy.backtested == accuracy.backtested && m.accuracy.live == accuracy.live
      && close(m.accuracy.typicalMiss, accuracy.typicalMiss) && close(m.accuracy.bias, accuracy.bias)
  }
}

private struct G: Decodable {
  struct Data: Decodable {
    let today: String
    let intake: [String: Double]
    let trend: [TrendPoint]
    let oura, watch, merged: [JAct]
    let profiles: [String: JProfile]
  }
  struct MaintCase: Decodable { let name, today, profile, activity, intake: String; let out: JMaint? }
  struct GoalCase: Decodable { let model: JModel?; let active: Double?; let out: JGoal? }
  struct SnapIn: Decodable { let activeKcal: Double?; let source: String }
  struct SnapCase: Decodable { let model: JModel?; let activity: SnapIn?; let out: JSnap? }
  struct ClampCase: Decodable { let n, out: Double }
  struct TdeeCase: Decodable { let to: String; let days: Int; let out: JTdee }
  struct SdCase: Decodable { let loggedDays, spanDays, weighIns: Int; let out: Double }
  struct StepM: Decodable { let gap, sd: Double }
  struct StepOut: Decodable { let x, p, gain: Double }
  struct StepCase: Decodable { let x, p: Double; let m: StepM?; let out: StepOut }
  struct Merge: Decodable { let oura: [JAct] }
  struct Rest: Decodable { let kcal: Double; let days: Int; let source: String }
  struct Age: Decodable { let b, t: String; let out: Int }
  struct Balance: Decodable { let days: Int; let eaten, burned, net, kgPerWeek: Double }
  struct Half: Decodable { let day, rule: String; let kcal: [Double]?; let perMetMin: Double? }
  struct Window: Decodable { let from, to, out: Double }
  struct IntoDay: Decodable { let iso, day: String; let out: Double }
  struct AfterNoon: Decodable { let iso: String; let out: Double }
  struct Fence: Decodable { let xs: [Double]; let q, out: Double? }
  struct SessionCase: Decodable { let body: JBody; let session: JSession; let out: Double }
  struct GymCase: Decodable { let d: JGymDay; let sessions: [JSession]; let body: JBody; let out: JGymOut? }
  struct ShiftNight: Decodable { let day: String; let end: Double }
  struct ShiftIn: Decodable { let activity: [JAct]; let halfHours: [String: [Double]]; let nights: [ShiftNight] }
  struct Live: Decodable {
    let day, at: String
    let through: String?
    let activeSoFar: Double?
    let raw, correction: Double
  }
  struct EveNight: Decodable { let day: String; let bedtimeStart: String? }
  struct EveningIn: Decodable {
    let today: String
    let activity: [JActDay]
    let nights: [EveNight]
    let lastMeals: [String: Double]
    let live: [Live]
    let marked: [String]
  }
  struct EveningCase: Decodable { let todaySource: String?; let out: JEveningOut }

  let data: Data
  let maintenance: [MaintCase]
  let goals: [GoalCase]
  let snapshots: [SnapCase]
  let clamp: [ClampCase]
  let tdee: [TdeeCase]
  let sd: [SdCase]
  let steps: [StepCase]
  let mergeIn: Merge
  let mergeOut: [JAct]
  let restIn: [JAct]
  let restOut: [Rest?]
  let mifflin: [Double]
  let ages: [Age]
  let balance: Balance
  let actDays: [JActDay]
  let split: JSplit
  let half: [Half]
  let windows: [Window]
  let intoDay: [IntoDay]
  let afterNoon: [AfterNoon]
  let fences: [Fence]
  let sessionKcals: [SessionCase]
  let gym: [GymCase]
  let shiftIn: ShiftIn
  let shifted: [JAct]
  let eveningIn: EveningIn
  let evening: [EveningCase]
  let shortEvening: JEveningOut

  struct P100: Decodable {
    let kcal, protein, carbs, fat: Double
    let fiber: Double?
    var p: Per100 { Per100(kcal: kcal, protein: protein, carbs: carbs, fat: fat, fiber: fiber) }
  }
  struct SFood: Decodable {
    let id, name, unit: String
    let per100: P100
    let portion: Double
    var f: SuggestFood { SuggestFood(id: id, name: name, unit: unit, per100: per100.p, portion: portion) }
  }
  struct SMeal: Decodable {
    struct I: Decodable { let foodId: String; let grams: Double }
    let id, name: String
    let items: [I]
    var m: SuggestMeal { SuggestMeal(id: id, name: name, items: items.map { ($0.foodId, $0.grams) }) }
  }
  struct SBase: Decodable {
    let meals: [SMeal]
    let uses, usualTime: [String: Double]
    let declined: [String]
  }
  struct SItem: Decodable {
    let foodId, name, unit: String
    let grams: Double
    let usual: Double?
  }
  struct SOut: Decodable {
    let key, name: String
    let mealId, note, addOn: String?
    let items: [SItem]
    let kcal, protein, carbs, fat, change, score: Double
    let meets: Bool
  }
  struct SCase: Decodable { let kcalLeft, proteinLeft, nowMin: Double; let out: [SOut] }
  struct LRow: Decodable { let a: [Double]; let sense: String; let b: Double }
  struct LOut: Decodable { let status: String; let x: [Double]?; let value: Double? }
  struct LCase: Decodable { let c: [Double]; let rows: [LRow]; let out: LOut }
  let suggestFoods: [SFood]
  let suggestBase: SBase
  let suggest: [SCase]
  let lp: [LCase]
}

@Suite struct SuggestFixtureTests {
  fileprivate let g = File.shared.goal

  @Test func linearProgram() {
    for c in g.lp {
      let rows = c.rows.map {
        LinearProgram.Row(a: $0.a, sense: $0.sense == "<=" ? .le : $0.sense == ">=" ? .ge : .eq, b: $0.b)
      }
      switch LinearProgram.solve(c.c, rows) {
      case .optimal(let x, let value):
        #expect(c.out.status == "optimal" && zip(x, c.out.x!).allSatisfy { close($0, $1) } && close(value, c.out.value))
      case .infeasible: #expect(c.out.status == "infeasible")
      case .unbounded: #expect(c.out.status == "unbounded")
      }
    }
  }

  @Test func suggestions() {
    for c in g.suggest {
      let out = MealSuggest.suggest(
        SuggestInput(
          kcalLeft: c.kcalLeft, proteinLeft: c.proteinLeft, meals: g.suggestBase.meals.map(\.m), foods: g.suggestFoods.map(\.f),
          uses: g.suggestBase.uses, usualTime: g.suggestBase.usualTime, nowMin: c.nowMin, declined: Set(g.suggestBase.declined)))
      #expect(out.map(\.name) == c.out.map(\.name), "\(c.kcalLeft)")
      for (a, b) in zip(out, c.out) {
        #expect(
          a.key == b.key && a.mealId == b.mealId && a.note == b.note && a.addOn == b.addOn && a.meets == b.meets
            && close(a.kcal, b.kcal) && close(a.protein, b.protein) && close(a.carbs, b.carbs) && close(a.fat, b.fat)
            && close(a.change, b.change) && close(a.score, b.score), "\(c.kcalLeft) \(a.name)")
        #expect(
          a.items.map(\.foodId) == b.items.map(\.foodId) && a.items.map(\.grams) == b.items.map(\.grams)
            && a.items.map(\.usual) == b.items.map(\.usual))
      }
    }
  }
}

@Suite struct GoalFixtureTests {
  fileprivate let g = File.shared.goal

  @Test func activeDaysAndResting() {
    // Specimen reads only Oura's activity (2026-11-21; the fixtures merged in
    // the Watch's): every Oura day with activity, in day order, and each
    // of the fixtures' Oura days matches.
    func oursHold(_ oura: [JAct], _ web: [JAct]) {
      let days = Energy.activeDays(oura.map(\.act))
      let active = oura.filter { $0.steps != nil || $0.activeKcal != nil }
      #expect(days.map(\.day) == active.map(\.day).sorted())
      let byDay = Dictionary(days.map { ($0.day, $0) }, uniquingKeysWith: { $1 })
      var matched = 0
      for b in web where b.source == "oura" {
        matched += 1
        #expect(byDay[b.day].map { b.same($0) } == true, "\(b.day)")
      }
      #expect(matched > 0)
    }
    oursHold(g.mergeIn.oura, g.mergeOut)
    oursHold(g.data.oura, g.data.merged)
    // A day without activity: no day.
    let o0 = DayActivity(day: "2026-11-10", source: .oura, steps: nil, activeKcal: nil, restingKcal: 1800, asOf: nil)
    #expect(Energy.activeDays([o0]).isEmpty)
    let rest = g.restIn.map(\.act)
    let outs = [
      Energy.restingFullDay(rest, today: "2026-11-07"), Energy.restingFullDay(rest, today: "2026-11-07", n: 2),
      Energy.restingFullDay(Array(rest.prefix(3)), today: "2026-11-07"),
    ]
    for (a, b) in zip(outs, g.restOut) {
      #expect(close(a?.kcal, b?.kcal) && a?.days == b?.days && a?.source.rawValue == b?.source)
    }
    #expect(close(Energy.mifflinStJeor(sex: .male, kg: 82.35, heightCm: 181, age: 34), g.mifflin[0]))
    #expect(close(Energy.mifflinStJeor(sex: .female, kg: 64, heightCm: 166.5, age: 38), g.mifflin[1]))
    #expect(close(Energy.mifflinStJeor(sex: .intersex, kg: 70.2, heightCm: 174, age: 29), g.mifflin[2]))
    #expect(close(Energy.mifflinStJeor(sex: .unspecified, kg: 70.2, heightCm: 174, age: 29), g.mifflin[3]))
    for c in g.ages { #expect(Energy.ageOn(c.b, c.t) == c.out) }
    let b = Energy.energyBalance([("a", 2000, 2500), ("b", nil, 2400), ("c", 2600.5, 2450)])!
    #expect(b.days == g.balance.days && close(b.eaten, g.balance.eaten) && close(b.net, g.balance.net) && close(b.kgPerWeek, g.balance.kgPerWeek))
  }

  @Test func tdeeAndKalman() {
    // goal.tdee[3], the 10-day window ("Needs at least 14 days"), is
    // skipped: the 14-day minimum is gone (audit 2026-12-07, 12); the app's
    // window is always 28 days.
    for c in g.tdee where c.days >= 14 {
      #expect(c.out.same(Energy.estimateTdee(intakeByDay: g.data.intake, trend: g.data.trend, to: c.to, days: c.days)), "\(c.to)")
    }
    #expect(g.tdee.filter { $0.days < 14 }.count == 1)
    for c in g.sd {
      let sd = Energy.measurementSd(
        loggedDays: c.loggedDays, spanDays: c.spanDays, weighIns: c.weighIns, intakeDaySd: Energy.Kalman.webIntakeDaySd)
      #expect(close(sd, c.out))
    }
    for c in g.steps {
      let r = Energy.kalmanStep(x: c.x, p: c.p, measured: c.m.map { ($0.gap, $0.sd) })
      #expect(close(r.x, c.out.x) && close(r.p, c.out.p) && close(r.gain, c.out.gain))
    }
  }

  @Test func maintenance() {
    for c in g.maintenance {
      let activity: [DayActivity] =
        c.activity == "merged" ? g.data.merged.map(\.act) : c.activity == "oura" ? g.data.oura.map(\.act) : []
      let m = Energy.estimateMaintenance(
        today: c.today, intakeByDay: c.intake == "all" ? g.data.intake : [:], trend: g.data.trend, activity: activity,
        profile: g.data.profiles[c.profile]!.basics)
      if let out = c.out {
        #expect(m.map { out.same($0) } == true, "\(c.name)")
      } else {
        #expect(m == nil, "\(c.name)")
      }
    }
  }

  @Test func goalsAndSnapshots() {
    for c in g.goals {
      let d = Energy.dayGoal(c.model?.model, activeKcal: c.active)
      #expect(close(d?.baseline, c.out?.baseline) && close(d?.activity, c.out?.activity) && close(d?.deficit, c.out?.deficit) && close(d?.total, c.out?.total))
    }
    for c in g.snapshots {
      let s = Energy.goalSnapshot(
        day: g.data.today, model: c.model?.model, restingFrom: "profile",
        activity: c.activity.map { ($0.activeKcal, $0.source) }, proteinG: 140)
      #expect((s == nil) == (c.out == nil))
      if let s, let o = c.out {
        #expect(
          s.kind == o.kind && s.total_kcal == o.total_kcal && s.baseline_kcal == o.baseline_kcal && s.resting_kcal == o.resting_kcal
            && s.resting_from == o.resting_from && s.digestion_kcal == o.digestion_kcal && s.adjustment_kcal == o.adjustment_kcal
            && s.activity_kcal == o.activity_kcal && s.activity_source == o.activity_source && s.deficit_kcal == o.deficit_kcal
            && s.protein_g == o.protein_g)
      }
    }
  }

  @Test func deficitClampKeepsTheSurplus() {
    for c in g.clamp { #expect(Energy.clampDeficit(c.n) == c.out, "\(c.n)") }
  }

  @Test func goalDirectionRoundTripsTheSignedDeficit() {
    for d in [-1000.0, -250, 0, 300, 1000] {
      let dir = Energy.GoalDirection(deficit: d)
      #expect(dir.deficit(abs(d)) == d)
    }
    #expect(Energy.GoalDirection(deficit: -1) == .surplus && Energy.GoalDirection(deficit: 0) == .maintain)
    #expect(Energy.GoalDirection.maintain.deficit(300) == 0)
  }

  @Test func halfHours() {
    let days = g.actDays.map(\.d)
    let s = ActivityMinutes.chooseSplit(days, today: g.data.today)
    #expect(s.rule.rawValue == g.split.rule && close(s.error, g.split.error) && s.days == g.split.days)
    for h in g.half {
      let d = days.first { $0.day == h.day }!
      let rule = SplitRule(rawValue: h.rule)!
      let k = ActivityMinutes.halfHourKcal(d, rule)
      #expect((k == nil) == (h.kcal == nil) && zip(k ?? [], h.kcal ?? []).allSatisfy { close($0, $1) })
      #expect(close(ActivityMinutes.kcalPerMetMin(d, rule), h.perMetMin))
    }
    let k48 = ActivityMinutes.halfHourKcal(days[1], .all)!
    for w in g.windows { #expect(close(ActivityMinutes.windowKcal(k48, from: w.from, to: w.to), w.out)) }
    for c in g.intoDay { #expect(close(ActivityMinutes.minutesIntoDay(c.iso, day: c.day), c.out), "\(c.iso)") }
    for c in g.afterNoon { #expect(ActivityMinutes.minutesAfterNoon(c.iso) == c.out, "\(c.iso)") }
    for f in g.fences {
      #expect(close(ActivityMinutes.quantile(f.xs, 0.25), f.q) && close(ActivityMinutes.upperFence(f.xs), f.out))
    }
  }

  /// The fixture's sessions have no sets, so they count at 3.5 MET. The
  /// cases Lytle's formula set (above 3.5 MET) are skipped: `sessionKcals`
  /// 1, 2, 4, 5, 10, 11, 13 and 14, and `gym` 0, 1, 6 and 7 (Lytle at the
  /// 6 MET cap; audit 2026-12-07, G1–G4).
  static let lytleSessionCases: Set<Int> = [1, 2, 4, 5, 10, 11, 13, 14]
  static let lytleGymCases: Set<Int> = [0, 1, 6, 7]

  @Test func gymCalories() {
    #expect(g.sessionKcals.count == 15 && g.gym.count == 8)
    for (i, c) in g.sessionKcals.enumerated() where !Self.lytleSessionCases.contains(i) {
      #expect(close(ActivityMinutes.sessionKcal(c.session.s, body: c.body.body), c.out), "\(i)")
    }
    for (i, c) in g.gym.enumerated() where !Self.lytleGymCases.contains(i) {
      let r = ActivityMinutes.gymCorrection(c.d.d, sessions: c.sessions.map(\.s), body: c.body.body)
      #expect((r == nil) == (c.out == nil))
      if let r, let o = c.out {
        #expect(
          r.activeKcal == o.activeKcal && r.gymKcal == o.gymKcal && r.watchKcal == o.watchKcal
            && r.sessions.map(\.start) == o.sessions.map(\.start))
      }
    }
  }

  @Test func nightShift() {
    let out = ActivityMinutes.shiftNightActivity(
      g.shiftIn.activity.map(\.act), halfHours: g.shiftIn.halfHours, nights: g.shiftIn.nights.map { ($0.day, $0.end) })
    #expect(out.count == g.shifted.count && zip(out, g.shifted).allSatisfy { $1.same($0) })
  }

  @Test func eveningEstimate() {
    let e = g.eveningIn
    // The Watch's activity isn't read since 2026-11-21, so its case is left out.
    for c in g.evening where c.todaySource != Device.appleWatch.rawValue {
      let m = EveningActivity.model(
        today: e.today, activity: e.activity.map(\.d), nights: e.nights.map { ($0.day, $0.bedtimeStart) },
        lastMeals: e.lastMeals,
        live: e.live.map {
          LiveEstimate(day: $0.day, at: $0.at, through: $0.through, activeSoFar: $0.activeSoFar, raw: $0.raw, correction: $0.correction)
        }, todaySource: c.todaySource.flatMap(Device.init(rawValue:)), markedEvenings: Set(e.marked))
      #expect(c.out.same(m), "\(c.todaySource ?? "none")")
    }
    let short = EveningActivity.model(
      today: e.today, activity: e.activity.suffix(10).map(\.d), nights: e.nights.map { ($0.day, $0.bedtimeStart) },
      lastMeals: [:], live: [], todaySource: .oura, markedEvenings: [])
    #expect(g.shortEvening.same(short))
  }
}
