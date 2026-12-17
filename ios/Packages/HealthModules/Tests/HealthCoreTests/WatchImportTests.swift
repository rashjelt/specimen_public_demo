import Foundation
import Testing

@testable import HealthCore

// A made-up workout (2026-11-29: the earlier values were the user's own).
private let start = Date(timeIntervalSince1970: 1_763_136_600)  // 2025-11-14T16:10:00Z

private func workout(
  _ activity: String, minutes: Double = 58, distance: Double? = nil, kcal: Double? = 372.6, avg: Double? = 118.4,
  max: Double? = 157, model: String? = "Watch", hardware: String? = "Watch7,1"
) -> WatchWorkoutSample {
  WatchWorkoutSample(
    id: "6F1C2A3E-0000-4000-8000-000000000001", activity: activity, start: start,
    end: start.addingTimeInterval(minutes * 60), durationS: minutes * 60, distanceM: distance, activeKcal: kcal, avgHr: avg,
    maxHr: max, model: model, hardware: hardware)
}

@Test func onlyTheWatchsOwnSamplesAreSaved() {
  #expect(WatchImport.isWatch(model: "Watch"))
  #expect(!WatchImport.isWatch(model: "iPhone"))
  #expect(!WatchImport.isWatch(model: "Oura"))
  #expect(!WatchImport.isWatch(model: nil))
  #expect(WatchImport.row(workout("Walking", model: nil)) == nil)
  #expect(WatchImport.row(workout("Walking", model: "iPhone")) == nil)
}

@Test func aGymWorkoutGoesToWorkoutsKeyedByItsId() throws {
  let row = try #require(WatchImport.row(workout("Traditional Strength Training")))
  #expect(row.table == .workouts)
  #expect(row.id == "6f1c2a3e-0000-4000-8000-000000000001")
  #expect(row.kind == "strength")
  #expect(row.activity == "Traditional Strength Training")
  #expect(row.startedAt == "2025-11-14T16:10:00.000Z")
  #expect(row.endedAt == "2025-11-14T17:08:00.000Z")
  #expect(row.durationS == 3480)
  #expect(row.activeKcal == 373)
  #expect(row.avgHr == 118)
  #expect(row.maxHr == 157)
  #expect(row.distanceM == nil)
}

@Test func aRunWithADistanceGoesToRunsAsTheIngestApiDid() throws {
  let run = try #require(WatchImport.row(workout("Running", minutes: 30, distance: 5012.4)))
  #expect(run.table == .runs)
  #expect(run.distanceM == 5012)
  // No distance (or under 100 m): a workout of kind running.
  let indoor = try #require(WatchImport.row(workout("Running", minutes: 30, distance: nil)))
  #expect(indoor.table == .workouts)
  #expect(indoor.kind == "running")
  #expect(try #require(WatchImport.row(workout("Running", distance: 50))).table == .workouts)
}

@Test func shortOrImplausibleValuesAreLeftOutNotChanged() {
  #expect(WatchImport.row(workout("Walking", minutes: 0.5)) == nil)
  #expect(WatchImport.row(workout("Walking", minutes: 24 * 60 + 1)) == nil)
  let odd = WatchImport.row(workout("Walking", kcal: -1, avg: 20, max: 250))
  #expect(odd?.activeKcal == nil)
  #expect(odd?.avgHr == nil)
  #expect(odd?.maxHr == nil)
}

@Test func kindsFollowTheWebsClassify() {
  #expect(WatchImport.classify("Functional Strength Training") == "strength")
  #expect(WatchImport.classify("Core Training") == "strength")
  #expect(WatchImport.classify("High Intensity Interval Training") == "hiit")
  #expect(WatchImport.classify("Hiking") == "walking")
  #expect(WatchImport.classify("Hand Cycling") == "cycling")
  #expect(WatchImport.classify("Yoga") == "other")
}

@Test func readingsKeepTheirValueAndDevice() throws {
  let night = WatchReadingSample(
    id: "AA00AA00-0000-4000-8000-000000000002", kind: .wristTemperature, start: start, end: start.addingTimeInterval(7200),
    value: 35.8214, model: "Watch", hardware: "Watch7,1")
  let row = try #require(WatchImport.row(night))
  #expect(row.id == "aa00aa00-0000-4000-8000-000000000002")
  #expect(row.kind == .wristTemperature)
  #expect(row.value == 35.8214)
  #expect(row.device == "Watch7,1")
  #expect(row.endedAt == "2025-11-14T18:10:00.000Z")
  let vo2 = WatchReadingSample(
    id: "x", kind: .vo2Max, start: start, end: start, value: 41.2, model: "Watch", hardware: nil)
  #expect(WatchImport.row(vo2)?.endedAt == nil)
  let oura = WatchReadingSample(
    id: "y", kind: .breathingRate, start: start, end: start, value: 14, model: "Oura", hardware: nil)
  #expect(WatchImport.row(oura) == nil)
  let zero = WatchReadingSample(id: "z", kind: .vo2Max, start: start, end: start, value: 0, model: "Watch", hardware: nil)
  #expect(WatchImport.row(zero) == nil)
}

@Test func theWatchsNameFromItsModel() {
  #expect(WatchImport.name(hardware: "Watch7,1") == "Apple Watch Series 9")
  #expect(WatchImport.name(hardware: "Watch7,5") == "Apple Watch Ultra 2")
  #expect(WatchImport.name(hardware: "Watch6,15") == "Apple Watch Series 8")
  #expect(WatchImport.name(hardware: "Watch7,40") == "Apple Watch (Watch7,40)")
  #expect(WatchImport.name(hardware: nil) == "Apple Watch")
}

@Test func theGymStreakCountsOnlyLoggedSessions() {
  let sessions = ["2025-11-12T11:00:00.000Z"]
  let runs = [
    TimedActivity(source: "oura", startedAt: "2025-11-13T07:00:00.000Z", durationS: 1800),
    TimedActivity(source: "manual", startedAt: "2025-11-13T07:01:00.000Z", durationS: 1800),
  ]
  let a = Today.activityTimes(sessions: sessions, runs: runs)
  #expect(a.sessions == sessions)
  #expect(a.runs == ["2025-11-13T07:01:00.000Z"])
}
