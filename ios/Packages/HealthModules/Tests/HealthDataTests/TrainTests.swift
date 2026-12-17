// Gym's writes and reads.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z
private let user = "00000000-0000-0000-0000-000000000001"

private func read<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T { try database.writer.read(fetch) }
private func write<T>(_ database: LocalDatabase, _ update: (Database) throws -> T) throws -> T { try database.writer.write(update) }

/// A template (Bench, Row), two past workouts and one today (TemplateTests too).
func gym() throws -> LocalDatabase {
  let database = try memoryDatabase()
  try write(database) { db in
    try insert(
      db, "exercises",
      json: """
        [{"id":"bench","user_id":"\(user)","name":"Bench Press","muscle_group":"Chest","equipment":"Barbell","is_dumbbell":false,
          "increment_kg":2.5,"created_at":"2026-10-01T00:00:00+00:00","rest_seconds":90,"note":null,"secondary_muscles":null},
         {"id":"row","user_id":"\(user)","name":"Seated Row","muscle_group":"Lats","equipment":"Cable","is_dumbbell":false,
          "increment_kg":5,"created_at":"2026-10-01T00:00:00+00:00","rest_seconds":60,"note":"seat 4","secondary_muscles":["Biceps"]},
         {"id":"curl","user_id":"\(user)","name":"Curl","muscle_group":"Biceps","equipment":"Dumbbell","is_dumbbell":true,
          "increment_kg":1,"created_at":"2026-10-01T00:00:00+00:00","rest_seconds":60,"note":null,"secondary_muscles":[]}]
        """)
    try insert(
      db, "workout_templates",
      json: #"[{"id":"t1","user_id":"\#(user)","name":"Full Body","created_at":"2026-10-01T00:00:00+00:00","archived":false}]"#)
    try insert(
      db, "template_exercises",
      json: """
        [{"id":"te1","user_id":"\(user)","template_id":"t1","exercise_id":"bench","position":0,"target_sets":2,"rep_low":8,"rep_high":10},
         {"id":"te2","user_id":"\(user)","template_id":"t1","exercise_id":"row","position":1,"target_sets":3,"rep_low":8,"rep_high":12}]
        """)
    try insert(
      db, "workout_sessions",
      json: """
        [{"id":"s1","user_id":"\(user)","template_id":"t1","performed_at":"2026-11-01T16:00:00+00:00","created_at":"2026-11-01T16:00:00+00:00","exercise_ids":null},
         {"id":"s2","user_id":"\(user)","template_id":"t1","performed_at":"2026-11-04T16:00:00+00:00","created_at":"2026-11-04T16:00:00+00:00","exercise_ids":null},
         {"id":"s3","user_id":"\(user)","template_id":"t1","performed_at":"2026-11-07T16:00:00+00:00","created_at":"2026-11-07T16:00:00+00:00","exercise_ids":null}]
        """)
    try insert(
      db, "sets",
      json: """
        [{"id":"a1","user_id":"\(user)","session_id":"s1","exercise_id":"bench","position":0,"reps":8,"weight_kg":60,"is_warmup":false,"rir":2,"created_at":"2026-11-01T16:00:00+00:00"},
         {"id":"b1","user_id":"\(user)","session_id":"s2","exercise_id":"bench","position":0,"reps":10,"weight_kg":60,"is_warmup":false,"rir":1,"created_at":"2026-11-04T16:00:00+00:00"},
         {"id":"b2","user_id":"\(user)","session_id":"s2","exercise_id":"bench","position":1,"reps":10,"weight_kg":62.5,"is_warmup":false,"rir":0,"created_at":"2026-11-04T16:00:00+00:00"},
         {"id":"b3","user_id":"\(user)","session_id":"s2","exercise_id":"curl","position":2,"reps":12,"weight_kg":10,"is_warmup":false,"rir":null,"created_at":"2026-11-04T16:00:00+00:00"},
         {"id":"c1","user_id":"\(user)","session_id":"s3","exercise_id":"bench","position":0,"reps":8,"weight_kg":65,"is_warmup":false,"rir":2,"created_at":"2026-11-07T16:00:00+00:00","done_at":"2026-11-07T16:05:00+00:00"}]
        """)
  }
  return database
}

private func set(_ id: String, _ ex: String, _ pos: Int, reps: Int, kg: Double, done: String? = nil) -> SetInput {
  SetInput(id: id, exercise_id: ex, position: pos, reps: reps, weight_kg: kg, is_warmup: false, rir: 2, done_at: done)
}

private func setIds(_ database: LocalDatabase, _ session: String) throws -> [String] {
  try read(database) { try String.fetchAll($0, sql: "SELECT id FROM sets WHERE session_id = ? ORDER BY position", arguments: [session]) }
}

@Suite struct SaveSessionSetsTests {
  @Test func savesTheSetsWithThePhonesIds() throws {
    let database = try gym()
    try database.saveSessionSets(
      sessionId: "s3", sets: [set("c1", "bench", 0, reps: 8, kg: 65, done: "2026-11-07T16:05:00.000Z"), set("n1", "bench", 1, reps: 8, kg: 67.5)],
      now: now)
    #expect(try setIds(database, "s3") == ["c1", "n1"])
    #expect(try read(database) { try Double.fetchOne($0, sql: "SELECT weight_kg FROM sets WHERE id = 'n1'") } == 67.5)
    // started_at from the first ✓, as the server sets it.
    let started: String? = try read(database) { try String.fetchOne($0, sql: "SELECT started_at FROM workout_sessions WHERE id = 's3'") }
    #expect(started.flatMap(parseMs) == parseMs("2026-11-07T16:05:00Z"))
  }

  @Test func aRirAboveFiveIsRefusedNeverSaved() throws {
    let database = try gym()
    let six = SetInput(id: "n1", exercise_id: "bench", position: 0, reps: 8, weight_kg: 67.5, is_warmup: false, rir: 6, done_at: nil)
    #expect(throws: InputError.self) { try database.saveSessionSets(sessionId: "s3", sets: [six], now: now) }
    #expect(try setIds(database, "s3") == ["c1"])
  }

  @Test func doneSavesTheEndTime() throws {
    let database = try gym()
    try database.saveSessionSets(sessionId: "s3", sets: [], finishedAt: "2026-11-07T17:00:00.000Z", now: now)
    #expect(try read(database) { try String.fetchOne($0, sql: "SELECT finished_at FROM workout_sessions WHERE id = 's3'") }
      == "2026-11-07T17:00:00.000Z")
    #expect(try setIds(database, "s3").isEmpty)
  }

  /// An older workout edited (2026-11-24): Done passes no end time and a ✓
  /// none of its own, so the workout keeps the end it had.
  @Test func editingAnOlderWorkoutKeepsItsEnd() throws {
    let database = try gym()
    try database.saveSessionSets(sessionId: "s3", sets: [], finishedAt: "2026-11-07T17:00:00.000Z", now: now)
    try database.saveSessionSets(
      sessionId: "s3", sets: [set("n1", "bench", 0, reps: 8, kg: 67.5, done: nil)], finishedAt: nil, now: now)
    #expect(try read(database) { try String.fetchOne($0, sql: "SELECT finished_at FROM workout_sessions WHERE id = 's3'") }
      == "2026-11-07T17:00:00.000Z")
  }

  @Test func aNewerSaveReplacesTheSets() throws {
    let database = try gym()
    try database.saveSessionSets(sessionId: "s3", sets: [set("n1", "bench", 0, reps: 8, kg: 67.5)], now: now)
    try database.saveSessionSets(sessionId: "s3", sets: [set("n1", "bench", 0, reps: 9, kg: 67.5)], now: now)
    #expect(try setIds(database, "s3") == ["n1"])
    #expect(try read(database) { try Int.fetchOne($0, sql: "SELECT reps FROM sets WHERE id = 'n1'") } == 9)
  }

  @Test func outOfRangeNumbersAreRefusedOnThePhone() throws {
    let database = try gym()
    #expect(throws: InputError.self) {
      try database.saveSessionSets(sessionId: "s3", sets: [set("x", "bench", 0, reps: 5000, kg: 60)], now: now)
    }
  }
}

@Suite struct SessionWriteTests {
  @Test func startSavesTheWorkout() throws {
    let database = try gym()
    let id = try database.startSession(templateId: "t1", now: now)
    try database.saveSessionSets(sessionId: id, sets: [set("n1", "bench", 0, reps: 8, kg: 60)], now: now)
    let row = try #require(try read(database) { try Row.fetchOne($0, sql: "SELECT * FROM workout_sessions WHERE id = ?", arguments: [id]) })
    #expect(row["performed_at"] as String == "2026-11-07T21:20:00.000Z" && row["template_id"] as String == "t1")
    #expect(try setIds(database, id) == ["n1"])
  }

  @Test func deletingAWorkoutDeletesItsSets() throws {
    let database = try gym()
    let id = try database.startSession(templateId: "t1", now: now)
    try database.saveSessionSets(sessionId: id, sets: [set("n1", "bench", 0, reps: 8, kg: 60)], now: now)
    try database.deleteSession(id: id, now: now)
    #expect(try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM sets WHERE id = 'n1'") } == 0)
    #expect(try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM workout_sessions WHERE id = ?", arguments: [id]) } == 0)
    try database.deleteSession(id: "s2", now: now)
    #expect(try setIds(database, "s2").isEmpty)
  }

  /// Step 3: the phone has every workout's sets, so no full download is waited for.
  @Test func emptyWorkoutsADayOldGo() throws {
    let database = try gym()
    try write(database) { db in
      try insert(
        db, "workout_sessions",
        json: """
          [{"id":"e1","user_id":"\(user)","template_id":"t1","performed_at":"2026-11-05T16:00:00+00:00","created_at":"2026-11-05T16:00:00+00:00","exercise_ids":null}]
          """)
    }
    let fresh = try database.startSession(templateId: "t1", now: now)
    let dayAgo = now.addingTimeInterval(-86_400)
    #expect(try database.deleteEmptySessions(startedBefore: dayAgo, now: now) == 1)
    let left = try read(database) { try String.fetchAll($0, sql: "SELECT id FROM workout_sessions ORDER BY id") }
    // The empty one from two days ago went; workouts with sets and the one just started stay.
    #expect(left == [fresh, "s1", "s2", "s3"].sorted())
  }

  @Test func theWorkoutsOwnList() throws {
    let database = try gym()
    try database.setSessionExercises(sessionId: "s3", exerciseIds: ["row", "bench"], now: now)
    let screen = try #require(try read(database) { try Readouts.session($0, id: "s3", now: now) })
    #expect(screen.exerciseIds == ["row", "bench"])
  }
}

@Suite struct ExerciseWriteTests {
  @Test func settingsPatchesMergeAndANoteCanBeCleared() throws {
    let database = try gym()
    try database.updateExerciseSettings(exerciseId: "row", patch: ExerciseSettingsPatch(restSeconds: 75), now: now)
    try database.updateExerciseSettings(exerciseId: "row", patch: ExerciseSettingsPatch(note: .some(nil)), now: now)
    let row = try #require(try read(database) { try Row.fetchOne($0, sql: "SELECT rest_seconds, note FROM exercises WHERE id = 'row'") })
    #expect((row["rest_seconds"] as Int) == 75)
    #expect((row["note"] as String?) == nil)
  }

  @Test func aNewExerciseIsCreatedOnce() throws {
    let database = try gym()
    let e = NewExercise(id: "new1", name: " Leg Press ", muscleGroup: "Quads", secondaryMuscles: nil, equipment: "Machine", incrementKg: 5)
    try database.createExercise(e, now: now)
    // Again (a retried tap): still one.
    try database.createExercise(e, now: now)
    #expect(try read(database) { try String.fetchAll($0, sql: "SELECT name FROM exercises WHERE id = 'new1'") } == ["Leg Press"])
    #expect(throws: InputError.self) {
      try database.createExercise(
        NewExercise(name: "X", muscleGroup: "Wings", secondaryMuscles: nil, equipment: "Machine", incrementKg: 1), now: now)
    }
  }
}

@Suite struct TemplateWriteTests {
  @Test func changingTheTemplateFreezesPastWorkouts() throws {
    let database = try gym()
    try database.changeTemplateExercise(templateId: "t1", from: "row", to: "curl", now: now)
    let lists = try read(database) { try String.fetchAll($0, sql: "SELECT exercise_ids FROM workout_sessions ORDER BY id") }
    #expect(lists == [#"["bench","row"]"#, #"["bench","row"]"#, #"["bench","row"]"#])
    let template = try #require(try read(database) { try Readouts.template($0) })
    #expect(template.items.map(\.exercise.id) == ["bench", "curl"])
  }

  @Test func addingKeepsThePhonesRowId() throws {
    let database = try gym()
    let added = try #require(try database.changeTemplateExercise(templateId: "t1", from: nil, to: "curl", now: now))
    let template = try #require(try read(database) { try Readouts.template($0) })
    #expect(template.items.map(\.id) == ["te1", "te2", added])
    #expect(template.items.last?.targetSets == 3)
  }

  @Test func addToTemplateWithItsNumbers() throws {
    let database = try gym()
    let e = NewExercise(id: "new1", name: "Leg Press", muscleGroup: "Quads", secondaryMuscles: ["Glutes"], equipment: "Machine", incrementKg: 5)
    try database.addExerciseToTemplate(
      templateId: "t1", exercise: e, numbers: TemplateNumbers(targetSets: 4, repLow: 10, repHigh: 15), now: now)
    let template = try #require(try read(database) { try Readouts.template($0) })
    let last = try #require(template.items.last)
    #expect(last.exercise.name == "Leg Press")
    #expect(last.targetSets == 4)
    #expect(last.repHigh == 15)
    #expect(throws: InputError.self) {
      try database.updateTemplateExercise(id: "te1", numbers: TemplateNumbers(targetSets: 3, repLow: 12, repHigh: 8), now: now)
    }
  }

  @Test func moveAndRemove() throws {
    let database = try gym()
    try database.moveTemplateExercise(id: "te2", up: true, now: now)
    #expect(try read(database) { try Readouts.template($0) }?.items.map(\.id) == ["te2", "te1"])
    try database.removeTemplateExercise(id: "te1", now: now)
    #expect(try read(database) { try Readouts.template($0) }?.items.map(\.id) == ["te2"])
    // Removing keeps the workouts it froze.
    #expect(try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM workout_sessions") } == 3)
  }

  @Test func musclesAndIncrement() throws {
    let database = try gym()
    try database.updateExerciseMuscles(exerciseId: "bench", primary: "Chest", secondary: ["Triceps", "Chest", "Triceps", "Wings"], now: now)
    try database.updateExerciseIncrement(exerciseId: "bench", kg: 1.25, now: now)
    let row = try #require(try read(database) { try Row.fetchOne($0, sql: "SELECT * FROM exercises WHERE id = 'bench'") })
    #expect(row["secondary_muscles"] as String == #"["Triceps"]"# && row["increment_kg"] as Double == 1.25)
    #expect(try read(database) { try Readouts.template($0) }?.items[0].exercise.musclesText == "Chest + ½ Triceps")
  }

  /// Shares are stored only when they differ from the defaults (the list's
  /// by name, else ½), as every listed muscle's share; a removed muscle
  /// loses its share; a share the server would refuse is refused here.
  @Test func sharesStoredOnlyWhenChanged() throws {
    let database = try gym()
    let stored = { (id: String) in
      try read(database) { try String.fetchOne($0, sql: "SELECT secondary_shares FROM exercises WHERE id = ?", arguments: [id]) }
    }
    try database.updateExerciseMuscles(
      exerciseId: "bench", primary: "Chest", secondary: ["Triceps", "Front delts"], shares: ["Triceps": 0.75], now: now)
    #expect(try stored("bench") == #"{"Front delts":0.5,"Triceps":0.75}"#)
    try database.updateExerciseMuscles(exerciseId: "bench", primary: "Chest", secondary: ["Front delts"], shares: ["Triceps": 0.75], now: now)
    #expect(try stored("bench") == nil)
    #expect(throws: InputError.self) {
      try database.updateExerciseMuscles(exerciseId: "bench", primary: "Chest", secondary: ["Triceps"], shares: ["Triceps": 0.6], now: now)
    }
    // A listed exercise: its own shares are the defaults, so nothing stored
    // until one changes; back to ½ is a change.
    try database.createExercise(
      NewExercise(id: "pd", name: "Lat Pulldown (Cable)", muscleGroup: "Back", secondaryMuscles: ["Biceps", "Forearms"],
        secondaryShares: ["Biceps": 0.75, "Forearms": 0.25], equipment: "Cable", incrementKg: 5), now: now)
    #expect(try stored("pd") == nil)
    try database.updateExerciseMuscles(
      exerciseId: "pd", primary: "Back", secondary: ["Biceps", "Forearms"], shares: ["Forearms": 0.25], now: now)
    #expect(try stored("pd") == #"{"Biceps":0.5,"Forearms":0.25}"#)
    let pd = try #require(try read(database) { try Readouts.exercises($0) }.first { $0.id == "pd" })
    #expect(pd.musclesText == "Back + ½ Biceps, ¼ Forearms")
  }

  /// A full set (1) for a second muscle is taken and read back (2026-11-26);
  /// 1.25 and a share for a muscle it doesn't list are refused, as the
  /// server refuses them.
  @Test func aFullShareIsTakenAndMoreIsRefused() throws {
    let database = try gym()
    try database.updateExerciseMuscles(
      exerciseId: "bench", primary: "Chest", secondary: ["Triceps", "Front delts"], shares: ["Triceps": 1], now: now)
    let stored = try read(database) { try String.fetchOne($0, sql: "SELECT secondary_shares FROM exercises WHERE id = 'bench'") }
    #expect(stored == #"{"Front delts":0.5,"Triceps":1}"#)
    let bench = try #require(try read(database) { try Readouts.exercises($0) }.first { $0.id == "bench" })
    #expect(bench.musclesText == "Chest, Triceps + ½ Front delts")
    #expect(throws: InputError.self) {
      try database.updateExerciseMuscles(exerciseId: "bench", primary: "Chest", secondary: ["Triceps"], shares: ["Triceps": 1.25], now: now)
    }
    #expect(throws: InputError.self) {
      try database.createExercise(
        NewExercise(name: "My Lunge", muscleGroup: "Quads", secondaryMuscles: ["Glutes"], secondaryShares: ["Glutes": 1.25],
          equipment: "Dumbbell", incrementKg: 2), now: now)
    }
    // A full set for a muscle the exercise doesn't list, as the server refuses.
    #expect(throws: InputError.self) {
      try database.createExercise(
        NewExercise(name: "My Lunge", muscleGroup: "Quads", secondaryMuscles: ["Glutes"], secondaryShares: ["Hamstrings": 1],
          equipment: "Dumbbell", incrementKg: 2), now: now)
    }
    try database.createExercise(
      NewExercise(id: "lunge", name: "My Lunge", muscleGroup: "Quads", secondaryMuscles: ["Glutes"], secondaryShares: ["Glutes": 1],
        equipment: "Dumbbell", incrementKg: 2), now: now)
    let lunge = try #require(try read(database) { try Readouts.exercises($0) }.first { $0.id == "lunge" })
    #expect(lunge.musclesText == "Quads, Glutes")
  }
}

@Suite struct TrainReadoutTests {
  @Test func theTab() throws {
    let database = try gym()
    let home = try read(database) { try Readouts.trainHome($0, now: now) }
    #expect(home.templates.map(\.name) == ["Full Body"])
    #expect(home.lastUsedId == "t1")
    #expect(home.recent.map(\.templateName) == ["Full Body", "Full Body", "Full Body"])
    #expect(home.recent.map(\.id) == ["s3", "s2", "s1"])
    #expect(home.recent[1].workingSets == 3)
    // 10 × 60 + 10 × 62.5 + 12 × 10 × 2 (Curl's two dumbbells)
    #expect(home.recent[1].volumeLoad == 1465)
    #expect(home.others.map(\.exercise.name) == ["Curl"])
    #expect(home.deload.level == .none)
    #expect(home.hrv == nil)
    let chest = try #require(home.hardSets.first { $0.group == "Chest" })
    // Four bench sets on food days 1.–7.11. (today is 7.11. at 23:20).
    #expect(chest.week == HardSetCount(sets: 4, direct: 4))
    #expect(chest.month.sets == 4 * 7 / 30.0)
  }

  @Test func hrvReadinessFromOuraNights() throws {
    let database = try gym()
    // 30 nights: 60 ms, the last 7 at 40 ms (well below the normal range).
    let today = FoodDay.dayKey(now)
    let rows = (0..<30).map { i -> String in
      let day = FoodDay.addDays(today, -29 + i)
      let hrv = i >= 23 ? 40 : 60 + (i % 3)
      return #"{"user_id":"\#(user)","day":"\#(day)","hrv_avg":\#(hrv),"total_sleep_s":25000,"bedtime_start":"\#(FoodDay.addDays(day, -1))T21:00:00+00:00","bedtime_end":"\#(day)T05:00:00+00:00","raw":{},"synced_at":"\#(day)T06:00:00+00:00"}"#
    }
    try write(database) { db in try insert(db, "oura_daily", json: "[\(rows.joined(separator: ","))]") }
    let home = try read(database) { try Readouts.trainHome($0, now: now) }
    #expect(home.hrvSource == .oura)
    #expect(home.hrv?.trend == .below)
    #expect(home.ouraConnected)
    #expect(Readiness.note(home.hrv).trendLow)
  }

  @Test func aWorkoutWithLastTimesNumbers() throws {
    let database = try gym()
    let screen = try #require(try read(database) { try Readouts.session($0, id: "s3", now: now) })
    #expect(screen.exerciseIds == ["bench", "row"])
    let bench = try #require(screen.library.first { $0.id == "bench" })
    #expect(bench.existingRows.map(\.id) == ["c1"])
    #expect(bench.existingRows[0].weight == "65")
    // Last time's RIR comes along for the placeholder and ✓.
    #expect(bench.previousWorking == [LastSet(reps: 10, weightKg: 60, rir: 1), LastSet(reps: 10, weightKg: 62.5, rir: 0)])
    // No profile row: RIR off, the server's default since 2026-11-13.
    #expect(!screen.showRir)
    let row = try #require(screen.library.first { $0.id == "row" })
    #expect(row.initialRows().count == 3)
    #expect(row.exercise.note == "seat 4")
    #expect(screen.library.map(\.exercise.name) == ["Bench Press", "Curl", "Seated Row"])
  }

  @Test func showRirReachesTheWorkout() throws {
    let database = try gym()
    try database.saveShowRir(true, now: now)
    #expect(try #require(try read(database) { try Readouts.session($0, id: "s3", now: now) }).showRir)
    try database.saveShowRir(false, now: now)
    #expect(try !(try #require(try read(database) { try Readouts.session($0, id: "s3", now: now) })).showRir)
  }

  /// The first Settings change of a new account makes the profile row with
  /// the server's defaults: RIR off (2026-11-13).
  @Test func aNewProfileStartsWithRirOff() throws {
    let database = try gym()
    try database.saveRestAfterLastSet(true, now: now)
    #expect(try !(try #require(try read(database) { try Readouts.session($0, id: "s3", now: now) })).showRir)
  }

  @Test func anExercisesHistory() throws {
    let database = try gym()
    let h = try #require(try read(database) { try Readouts.exerciseHistory($0, id: "bench", now: now) })
    #expect(h.sessions == 3)
    let top: [Double?] = [60, 62.5, 65]
    #expect(h.chart.map(\.top) == top)
    // Epley on reps + RIR: 60 × (1 + 10/30), 62.5 × (1 + 10/30), 65 × (1 + 10/30), rounded.
    let e1rm: [Double?] = [80, 83, 87]
    #expect(h.chart.map(\.e1rm) == e1rm)
    #expect(h.volume.current == 520)
  }
}
