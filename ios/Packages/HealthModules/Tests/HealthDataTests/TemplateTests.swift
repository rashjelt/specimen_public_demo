// Several templates (2026-11-12): a workout follows its own template, the
// last-used choice, the template writes, delete, duplicate and save
// as template. The fixture is TrainTests' gym() (Full Body: Bench, Row).
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z
private let user = "00000000-0000-0000-0000-000000000001"

private func read<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T { try database.writer.read(fetch) }
private func home(_ database: LocalDatabase) throws -> TrainHome { try read(database) { try Readouts.trainHome($0, now: now) } }
private func screen(_ database: LocalDatabase, _ id: String) throws -> SessionScreen {
  try #require(try read(database) { try Readouts.session($0, id: id, now: now) })
}

/// gym() plus Arms (Curl, 4 × 10–15, made after Full Body) and a workout
/// done from it yesterday.
private func twoTemplates() throws -> LocalDatabase {
  let database = try gym()
  try database.writer.write { db in
    try insert(
      db, "workout_templates",
      json: #"[{"id":"t2","user_id":"\#(user)","name":"Arms","created_at":"2026-10-02T00:00:00+00:00","archived":false}]"#)
    try insert(
      db, "template_exercises",
      json: #"[{"id":"te3","user_id":"\#(user)","template_id":"t2","exercise_id":"curl","position":0,"target_sets":4,"rep_low":10,"rep_high":15}]"#)
    try insert(
      db, "workout_sessions",
      json: #"[{"id":"s4","user_id":"\#(user)","template_id":"t2","performed_at":"2026-11-06T16:00:00+00:00","created_at":"2026-11-06T16:00:00+00:00","exercise_ids":null}]"#)
  }
  return database
}

@Suite struct TemplateReadoutTests {
  @Test func aWorkoutFollowsItsOwnTemplate() throws {
    let database = try twoTemplates()
    let arms = try screen(database, "s4")
    #expect(arms.templateId == "t2")
    #expect(arms.exerciseIds == ["curl"])
    let curl = try #require(arms.library.first { $0.id == "curl" })
    #expect(curl.targetSets == 4)
    // Full Body's workout still has Full Body's list and numbers.
    let full = try screen(database, "s3")
    #expect(full.templateId == "t1")
    #expect(full.exerciseIds == ["bench", "row"])
    #expect(full.library.first { $0.id == "bench" }?.targetSets == 2)
    // A workout without a template: no list but its sets, 3 sets of up to 12.
    let empty = try database.startSession(templateId: nil, now: now)
    let none = try screen(database, empty)
    #expect(none.templateId == nil)
    #expect(none.templateIds.isEmpty)
    #expect(none.exerciseIds.isEmpty)
    #expect(none.library.first { $0.id == "bench" }?.targetSets == 3)
  }

  @Test func theLastUsedTemplateIsChosen() throws {
    let database = try twoTemplates()
    var h = try home(database)
    #expect(h.templates.map(\.name) == ["Full Body", "Arms"])
    // s3 (Full Body) is newer than s4 (Arms).
    #expect(h.lastUsedId == "t1")
    #expect(h.chosen(nil)?.id == "t1")
    #expect(h.chosen("t2")?.id == "t2")
    #expect(h.chosen("gone")?.id == "t1")
    _ = try database.startSession(templateId: "t2", now: now)
    h = try home(database)
    #expect(h.lastUsedId == "t2")
    // Deleted, its workouts lose the link: the newest one left decides.
    try database.deleteTemplate(id: "t2", now: now)
    h = try home(database)
    #expect(h.lastUsedId == "t1")
    #expect(h.templates.map(\.id) == ["t1"])
  }

  @Test func noWorkoutFromATemplateYetChoosesTheOldest() throws {
    let database = try twoTemplates()
    try database.writer.write { try $0.execute(sql: "UPDATE workout_sessions SET template_id = NULL") }
    let h = try home(database)
    #expect(h.lastUsedId == nil)
    #expect(h.chosen(nil)?.name == "Full Body")
    #expect(h.recent.allSatisfy { $0.templateName == nil })
  }

  @Test func otherExercisesAreOnNoTemplate() throws {
    // Curl has sets and is on Arms only: not an other exercise.
    #expect(try home(try twoTemplates()).others.isEmpty)
    #expect(try home(try gym()).others.map(\.exercise.name) == ["Curl"])
  }

  @Test func yourExercisesListsEveryTemplatesExercisesWithTheirSets() throws {
    // gym(): Bench and Row on Full Body, Curl with sets on no template.
    let gymHome = try home(try gym())
    #expect(gymHome.onTemplate.map(\.id).sorted() == ["bench", "row"])
    let curl = try #require(gymHome.others.first)
    // On Arms, archived: Curl moves over with the same sets.
    let database = try twoTemplates()
    try database.setTemplateArchived(id: "t2", archived: true, now: now)
    var h = try home(database)
    #expect(h.others.isEmpty)
    #expect(h.onTemplate.first { $0.id == "curl" }?.setCount == curl.setCount)
    // On a template but not done yet: still listed, with 0 sets.
    try database.writer.write { try $0.execute(sql: "DELETE FROM sets WHERE exercise_id = 'curl'") }
    h = try home(database)
    #expect(h.onTemplate.first { $0.id == "curl" }?.setCount == 0)
  }

  @Test func doneAsksOnlyForARecentWorkoutWithoutATemplate() throws {
    let database = try gym()
    let fresh = try screen(database, try database.startSession(templateId: nil, now: now.addingTimeInterval(-23 * 3600)))
    #expect(fresh.asksToSaveAsTemplate(now: now))
    let old = try screen(database, try database.startSession(templateId: nil, now: now.addingTimeInterval(-25 * 3600)))
    #expect(!old.asksToSaveAsTemplate(now: now))
    #expect(!(try screen(database, "s3")).asksToSaveAsTemplate(now: now))
  }
}

@Suite struct TemplateKindTests {
  @Test func createAndRename() throws {
    let database = try gym()
    let id = try database.createTemplate(name: "  Legs ", now: now)
    try database.renameTemplate(id: id, name: "Leg Day", now: now)
    try database.renameTemplate(id: id, name: "Legs B", now: now)
    #expect(try home(database).templates.map(\.name) == ["Full Body", "Legs B"])
    #expect(throws: InputError.self) { try database.createTemplate(name: "   ", now: now) }
    #expect(throws: InputError.self) { try database.renameTemplate(id: id, name: String(repeating: "x", count: 121), now: now) }
  }

  /// Archive template (2026-11-12): off the chips and never chosen; the
  /// workouts keep their link and title; Restore brings it back.
  @Test func archiveAndRestore() throws {
    let database = try twoTemplates()
    try database.setTemplateArchived(id: "t1", archived: true, now: now)
    var h = try home(database)
    #expect(h.templates.map(\.id) == ["t1", "t2"])
    #expect(h.active.map(\.id) == ["t2"])
    #expect(h.archived.map(\.id) == ["t1"])
    // s3 (Full Body, archived) is the newest: the newest workout left decides.
    #expect(h.lastUsedId == "t2")
    #expect(h.chosen("t1")?.id == "t2")
    #expect(h.recent.first?.templateName == "Full Body")
    #expect(try screen(database, "s3").templateId == "t1")
    try database.setTemplateArchived(id: "t1", archived: false, now: now)
    h = try home(database)
    #expect(h.active.map(\.id) == ["t1", "t2"])
    #expect(h.lastUsedId == "t1")
  }

  @Test func setASessionsTemplate() throws {
    let database = try twoTemplates()
    try database.setSessionTemplate(sessionId: "s3", templateId: "t2", now: now)
    #expect(try screen(database, "s3").templateId == "t2")
  }

  @Test func aDeletedTemplateLeavesItsWorkoutsListsAndSets() throws {
    let database = try gym()
    try database.deleteTemplate(id: "t1", now: now)
    let sessions = try read(database) {
      try Row.fetchAll($0, sql: "SELECT template_id, exercise_ids FROM workout_sessions ORDER BY id")
    }
    #expect(sessions.map { $0["template_id"] as String? } == [nil, nil, nil])
    #expect(sessions.map { $0["exercise_ids"] as String? } == Array(repeating: #"["bench","row"]"#, count: 3))
    #expect(try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM sets") } == 5)
    #expect(try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM template_exercises") } == 0)
    // The workout opens with its list; nothing to update on a template.
    let s3 = try screen(database, "s3")
    #expect(s3.exerciseIds == ["bench", "row"])
    #expect(s3.templateId == nil)
    #expect(try home(database).templates.isEmpty)
  }

  /// The phone's trigger freezes a template's workouts before its rows
  /// change, as the server's did.
  @Test func aTemplateRowsNumbersFreezeItsWorkouts() throws {
    let database = try twoTemplates()
    try database.updateTemplateExercise(id: "te3", numbers: TemplateNumbers(targetSets: 5, repLow: 10, repHigh: 15), now: now)
    try database.updateTemplateExercise(id: "te3", numbers: TemplateNumbers(targetSets: 6, repLow: 10, repHigh: 15), now: now)
    #expect(try read(database) { try String.fetchOne($0, sql: "SELECT exercise_ids FROM workout_sessions WHERE id = 's4'") } == #"["curl"]"#)
  }
}

@Suite struct TemplateCopyTests {
  @Test func duplicateCopiesTheExercisesAndTheirNumbers() throws {
    let database = try gym()
    let copy = try database.duplicateTemplate(id: "t1", name: "Full Body (copy)", now: now)
    let t = try #require(try read(database) { try Readouts.template($0, id: copy) })
    #expect(t.name == "Full Body (copy)")
    #expect(t.items.map(\.exercise.id) == ["bench", "row"])
    #expect(t.items.map(\.targetSets) == [2, 3])
    #expect(t.items.map(\.repHigh) == [10, 12])
    // The original is untouched and its workouts still follow it.
    #expect(try read(database) { try Readouts.template($0, id: "t1") }?.items.map(\.id) == ["te1", "te2"])
    #expect(try read(database) { try String.fetchOne($0, sql: "SELECT exercise_ids FROM workout_sessions WHERE id = 's1'") } == nil)
  }

  @Test func saveAWorkoutAsATemplate() throws {
    let database = try gym()
    let id = try database.startSession(templateId: nil, now: now)
    try database.setSessionExercises(sessionId: id, exerciseIds: ["row", "bench", "curl"], now: now)
    let warmup = SetInput(id: "w", exercise_id: "row", position: 0, reps: 10, weight_kg: 20, is_warmup: true, rir: nil, done_at: nil)
    let sets = [warmup] + (1...4).map {
      SetInput(id: "r\($0)", exercise_id: "row", position: $0, reps: 10, weight_kg: 50, is_warmup: false, rir: 2, done_at: nil)
    } + [SetInput(id: "b1", exercise_id: "bench", position: 5, reps: 8, weight_kg: 60, is_warmup: false, rir: 2, done_at: nil)]
    try database.saveSessionSets(sessionId: id, sets: sets, now: now)
    let template = try database.saveWorkoutAsTemplate(sessionId: id, name: "Pull", now: now)
    let t = try #require(try read(database) { try Readouts.template($0, id: template) })
    #expect(t.name == "Pull")
    // In the workout's order; its working sets (at least 1), 8–12 reps.
    #expect(t.items.map(\.exercise.id) == ["row", "bench", "curl"])
    #expect(t.items.map(\.targetSets) == [4, 1, 1])
    #expect(t.items.allSatisfy { $0.repLow == 8 && $0.repHigh == 12 })
    let s = try screen(database, id)
    #expect(s.templateId == template)
    #expect(!s.asksToSaveAsTemplate(now: now))
    #expect(try home(database).recent.first { $0.id == id }?.templateName == "Pull")
  }
}
