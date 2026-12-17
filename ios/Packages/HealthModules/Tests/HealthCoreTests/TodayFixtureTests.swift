// Step 6a's fixed answers (ios/Fixtures/web-logic.json → today): the gym and
// food streaks, the gym streak's session times with cross-source duplicates
// removed, HRV vs the 14 nights before, last meal → bed, the missing-night
// text and profileComplete.
import Foundation
import Testing

@testable import HealthCore

private struct File: Decodable {
  let today: T
  static let shared: File = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url))
  }()
}

private struct JStreak: Decodable { let streak, thisWeek: Int; let thisWeekMet: Bool }
private struct JTimed: Decodable {
  let source, startedAt: String
  let durationS: Double
  var timed: TimedActivity { TimedActivity(source: source, startedAt: startedAt, durationS: durationS) }
}
private struct JMark: Decodable { let alcoholG, drinks, nicotine: Double }
private struct JNight: Decodable {
  let day, source: String
  let hrv: Double?
  let asleepS: Double?
  let sleepScore: Double?
  let mark: JMark?
  var night: Night {
    Night(
      day: day, source: Device(rawValue: source)!, asleepS: asleepS, hrv: hrv, sleepScore: sleepScore,
      mark: mark.map { NightMark(alcoholG: $0.alcoholG, drinks: $0.drinks, nicotine: $0.nicotine) })
  }
}

private struct T: Decodable {
  struct Weekly: Decodable { let days: [String]; let min: Int; let today: String; let out: JStreak }
  struct Daily: Decodable { let days: [String]; let today: String; let out: Int }
  struct Activity: Decodable {
    struct Out: Decodable { let sessions, runs: [String] }
    let sessions: [String]
    let strength, runs: [JTimed]
    let out: Out
  }
  struct Pair: Decodable { let a, b: JTimed; let out: Bool }
  struct HrvBefore: Decodable { let day, source: String; let days: Int; let out: Double? }
  struct MealToBed: Decodable { let meal, bed: String?; let out: Double? }
  struct Missing: Decodable { let oura, watch: Bool; let out: String }
  struct Profile: Decodable { let sex: String?; let heightCm: Double?; let birthDate: String?; let out: Bool }
  struct Review: Decodable {
    struct Entry: Decodable {
      struct Item: Decodable { let grams: Double; let per100: P }
      struct P: Decodable { let kcal, protein, carbs, fat: Double; let fiber: Double? }
      let day: String
      let eatenAt: String?
      let items: [Item]
      let notMeal: Bool?
      let alcoholG: Double?
      var entry: EntryLike {
        EntryLike(
          day: day, eatenAt: eatenAt,
          items: items.map {
            .init(
              grams: $0.grams,
              per100: Per100(
                kcal: $0.per100.kcal, protein: $0.per100.protein, carbs: $0.per100.carbs, fat: $0.per100.fat,
                fiber: $0.per100.fiber))
          }, notMeal: notMeal ?? false, alcoholG: alcoholG ?? 0)
      }
    }
    struct Point: Decodable { let date: String; let trend: Double }
    struct Act: Decodable { let sessions, runs: [String] }
    struct Subst: Decodable { let alcoholG, caffeineMg, nicotineUnits: Double }
    struct Out: Decodable {
      struct A: Decodable { let standardDrinks: Double; let days: Int }
      struct N: Decodable { let units: Double; let days: Int }
      struct C: Decodable { let avgMg: Double; let days: Int }
      let week: Int
      let from, to: String
      let daysLogged: Int
      let avgKcal, kcalTarget, avgProtein, proteinTarget, weightChangeKg: Double?
      let gym, runs: Int
      let avgSleep, avgAsleepMin, avgHrv: Double?
      let hrvSource: String?
      let photos: Bool?
      let alcohol: A?
      let nicotine: N?
      let caffeine: C?
    }
    struct Case: Decodable {
      let `case`, today, goal: String
      let proteinTarget: Double?
      let nights: [JNight]
      let hrvSource: String?
      let photos: Bool?
      let substances: Bool
      let out: Out
    }
    let entries: [Entry]
    let fasted: [String]
    let trend: [Point]
    let activity: Act
    let substances: [String: Subst]
    let cases: [Case]
  }
  let weekly: [Weekly]
  let daily: [Daily]
  let review: Review
  let activity: Activity
  let sameWorkout: [Pair]
  let nights: [JNight]
  let hrvBefore: [HrvBefore]
  let mealToBed: [MealToBed]
  let missing: [Missing]
  let profileComplete: [Profile]
}

private let t = File.shared.today

@Test func weeklyStreaksMatchTheWeb() {
  for c in t.weekly {
    let s = Today.weeklyStreak(c.days, minPerWeek: c.min, today: c.today)
    #expect(
      s == WeeklyStreak(streak: c.out.streak, thisWeek: c.out.thisWeek, thisWeekMet: c.out.thisWeekMet), "\(c.today) min \(c.min)")
  }
}

@Test func dailyStreaksMatchTheWeb() {
  for c in t.daily { #expect(Today.dailyStreak(c.days, today: c.today) == c.out, "\(c.today)") }
}

@Test func activityTimesMatchTheWeb() {
  for p in t.sameWorkout { #expect(Today.sameWorkout(p.a.timed, p.b.timed) == p.out, "\(p.a.startedAt) \(p.b.startedAt)") }
  // Specimen departs from the fixtures (Apple Health plan 21): the gym streak
  // counts only logged sessions, never recorded strength workouts; runs as
  // the fixtures have them.
  let a = Today.activityTimes(sessions: t.activity.sessions, runs: t.activity.runs.map(\.timed))
  #expect(a.sessions == t.activity.sessions)
  #expect(!t.activity.strength.isEmpty && a.sessions.count < t.activity.out.sessions.count)
  #expect(a.runs == t.activity.out.runs)
}

@Test func hrvAverageBeforeMatchesTheWeb() {
  let nights = t.nights.map(\.night)
  for c in t.hrvBefore {
    let night = nights.first { $0.day == c.day && $0.source.rawValue == c.source }!
    let v = Today.hrvAverageBefore(nights, night, days: c.days)
    switch (v, c.out) {
    case (nil, nil): break
    case (let x?, let y?): #expect(abs(x - y) <= 1e-9 * max(1, abs(y)), "\(c.day) \(c.source)")
    default: Issue.record("\(c.day) \(c.source): \(String(describing: v)) vs \(String(describing: c.out))")
    }
  }
}

@Test func mealToBedAndTextsMatchTheWeb() {
  for c in t.mealToBed { #expect(Today.mealToBedMinutes(c.meal, c.bed) == c.out, "\(String(describing: c.meal)) \(String(describing: c.bed))") }
  // The Watch isn't read since 2026-11-21: only the cases without it.
  for c in t.missing where !c.watch { #expect(Today.missingNightText(oura: c.oura) == c.out) }
  for c in t.profileComplete {
    let p = ProfileBasics(sex: c.sex.flatMap(Sex.init(rawValue:)), heightCm: c.heightCm, birthDate: c.birthDate)
    #expect(Today.profileComplete(p) == c.out)
  }
}

private func near(_ a: Double?, _ b: Double?) -> Bool {
  switch (a, b) {
  case (nil, nil): return true
  case (let x?, let y?): return abs(x - y) <= 1e-9 * max(1, abs(y))
  default: return false
  }
}

@Test func weeklyReviewMatchesTheWeb() {
  let r = t.review
  let days = Nutrition.summarizeDays(r.entries.map(\.entry), fasted: Set(r.fasted))
  let trend = r.trend.map { TrendPoint(date: $0.date, kg: $0.trend, trend: $0.trend) }
  let subst = r.substances.mapValues {
    DaySubstances(alcoholG: $0.alcoholG, caffeineMg: $0.caffeineMg, nicotineUnits: $0.nicotineUnits)
  }
  let goal: (String) -> Double? = { d in d == "2026-11-03" ? nil : 2200 + Double(Int(d.suffix(2))! % 3) * 50 }
  for c in r.cases {
    let v = Today.weeklyReview(
      today: c.today, days: days, goal: c.goal == "none" ? { _ in nil } : goal, proteinTarget: c.proteinTarget,
      trend: trend, sessions: r.activity.sessions, runs: r.activity.runs, nights: c.nights.map(\.night),
      hrvSource: c.hrvSource.flatMap(Device.init(rawValue:)), photos: c.photos, substances: c.substances ? subst : nil)
    let o = c.out
    #expect(v.week == o.week && v.from == o.from && v.to == o.to && v.daysLogged == o.daysLogged, "\(c.case)")
    #expect(near(v.avgKcal, o.avgKcal) && near(v.kcalTarget, o.kcalTarget) && near(v.avgProtein, o.avgProtein), "\(c.case)")
    #expect(near(v.proteinTarget, o.proteinTarget) && near(v.weightChangeKg, o.weightChangeKg), "\(c.case)")
    #expect(v.gym == o.gym && v.runs == o.runs && v.hrvSource?.rawValue == o.hrvSource && v.photos == o.photos, "\(c.case)")
    #expect(near(v.avgSleep, o.avgSleep) && near(v.avgAsleepMin, o.avgAsleepMin) && near(v.avgHrv, o.avgHrv), "\(c.case)")
    #expect(near(v.alcohol?.standardDrinks, o.alcohol?.standardDrinks) && v.alcohol?.days == o.alcohol?.days, "\(c.case)")
    #expect(near(v.nicotine?.units, o.nicotine?.units) && v.nicotine?.days == o.nicotine?.days, "\(c.case)")
    #expect(near(v.caffeine?.avgMg, o.caffeine?.avgMg) && v.caffeine?.days == o.caffeine?.days, "\(c.case)")
  }
}
