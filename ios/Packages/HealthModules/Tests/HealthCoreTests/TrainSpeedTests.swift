// Train's speed fixes (2026-11-12): each faster function against the code
// it replaced (kept here as the reference), on seeded random inputs, so the
// output stays exactly the same.
import Foundation
import Testing

@testable import HealthCore

@Suite struct TrainSpeedTests {
  /// The replaced Muscles.of: the name guess always.
  static func oldOf(name: String, muscleGroup: String, secondary: [String]?) -> ExerciseMuscles {
    let g = Muscles.guess(name)
    let legacy = [
      "Arms": ["Biceps", "Triceps", "Forearms"], "Legs": ["Quads", "Glutes", "Hamstrings", "Calves"],
      "Shoulders": ["Front delts", "Side delts", "Rear delts"],
    ]
    let primary: String
    if Muscles.isMuscle(muscleGroup) {
      primary = muscleGroup
    } else if let options = legacy[muscleGroup] {
      primary = options.contains(g.primary) ? g.primary : options[0]
    } else {
      primary = g.primary
    }
    var seen = Set<String>()
    let list = (secondary?.filter(Muscles.isMuscle) ?? g.secondary).filter { seen.insert($0).inserted }
    return ExerciseMuscles(primary: primary, secondary: list.filter { $0 != primary })
  }

  @Test func musclesOfGuessesOnlyWhenNeeded() {
    let names = [
      "Bench Press", "Lat Pulldown", "Bicep Curl (Dumbbell)", "Squat", "Leg Curl", "Face Pull", "Calf Raise", "Thing",
      "Pull Up", "Squat (Barbell)",
    ]
    let groups = Muscles.all + ["Arms", "Legs", "Shoulders", "Other"]
    let lists: [[String]?] = [nil, [], ["Triceps"], ["Chest", "Chest", "Nope"], ["Biceps", "Forearms"]]
    for n in names {
      for g in groups {
        for l in lists {
          // The old muscles with the list's shares (2026-11-24) on top.
          let old = Self.oldOf(name: n, muscleGroup: g, secondary: l)
          let want = ExerciseMuscles(
            primary: old.primary, secondary: old.secondary, shares: ExerciseCatalog.shares(forName: n) ?? [:])
          #expect(Muscles.of(name: n, muscleGroup: g, secondary: l) == want)
        }
      }
    }
  }

  /// The replaced sessionExerciseIds: a search of the list for each id.
  static func oldSessionExerciseIds(own: [String]?, template: [String], withSets: [String], known: Set<String>) -> [String] {
    var out: [String] = []
    for id in (own ?? template) + withSets where known.contains(id) && !out.contains(id) { out.append(id) }
    return out
  }

  @Test func sessionExerciseIdsAsBefore() {
    var r = SeededRandom(state: 7)
    func ids(_ n: Int) -> [String] { (0..<n).map { _ in "e\(Int.random(in: 0..<30, using: &r))" } }
    for _ in 0..<2_000 {
      let own: [String]? = Bool.random(using: &r) ? ids(Int.random(in: 0..<12, using: &r)) : nil
      let template = ids(Int.random(in: 0..<10, using: &r))
      let withSets = ids(Int.random(in: 0..<10, using: &r))
      let known = Set(ids(Int.random(in: 0..<30, using: &r)))
      #expect(
        SessionSets.sessionExerciseIds(own: own, template: template, withSets: withSets, known: known)
          == Self.oldSessionExerciseIds(own: own, template: template, withSets: withSets, known: known))
    }
  }

  /// The replaced weeklySets: every set's time parsed again.
  static func oldWeeklySets(_ sets: [DeloadSet], today: String) -> [DeloadResult.Week] {
    var counts: [String: Double] = [:]
    var first: String?
    for s in sets {
      guard let at = Timestamp.parse(s.date) else { continue }
      let d = FoodDay.dayKey(at)
      if first == nil || d < first! { first = d }
      if s.isWarmup { continue }
      counts[FoodDay.weekStart(d), default: 0] += 1
    }
    var out: [DeloadResult.Week] = []
    let last = FoodDay.addDays(FoodDay.weekStart(today), -7)
    for i in 0..<12 {
      let start = FoodDay.addDays(last, -7 * i)
      guard let first, FoodDay.addDays(start, 6) >= first else { break }
      out.append(.init(start: start, sets: counts[start] ?? 0))
    }
    return out
  }

  @Test func deloadAsBefore() {
    var r = SeededRandom(state: 11)
    let today = "2026-11-12"
    for round in 0..<40 {
      var sets: [DeloadSet] = []
      for k in 0..<Int.random(in: 0..<60, using: &r) {
        let day = FoodDay.addDays(today, -Int.random(in: 0..<100, using: &r))
        let hour = Int.random(in: 0..<24, using: &r)
        let date = k % 9 == 0 ? "bad" : "\(day)T\(hour < 10 ? "0" : "")\(hour):15:00+00:00"
        for j in 0..<Int.random(in: 1..<12, using: &r) {
          sets.append(
            DeloadSet(
              date: date, exerciseId: "e\(Int.random(in: 0..<6, using: &r))", reps: Double(Int.random(in: 1...15, using: &r)),
              weightKg: Double(Int.random(in: 0...80, using: &r)) * 2.5, isWarmup: j == 0, rir: round % 2 == 0 ? nil : 2))
        }
      }
      #expect(Deload.weeklySets(sets, today: today) == Self.oldWeeklySets(sets, today: today))
      // strengthTrend's day filter goes through the cache: the same as
      // keeping only the sets whose own time is in the window.
      let from = FoodDay.addDays(today, -Deload.strengthDays)
      let kept = sets.filter { s in Timestamp.parse(s.date).map { FoodDay.dayKey($0) >= from } ?? false }
      #expect(Deload.strengthTrend(sets, today: today) == Deload.strengthTrend(kept, today: today))
    }
  }
}
