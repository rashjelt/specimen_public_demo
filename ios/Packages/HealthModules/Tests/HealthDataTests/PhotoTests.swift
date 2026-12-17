// Step 8b1: the photo readouts without rows (the defaults) and the
// three photo writes: what they change on the phone.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private func settingsRows(_ database: LocalDatabase) throws -> Int {
  try database.writer.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM photo_settings") ?? 0 }
}
private func settings(_ database: LocalDatabase) throws -> PhotoSettings { try database.writer.read { try Readouts.photoSettings($0) } }
private func due(_ database: LocalDatabase, _ today: String) throws -> PhotoDayDue? {
  try database.writer.read { try Readouts.photoDay($0, today: today) }
}
private func refused(_ write: () throws -> Void) -> String? {
  do { try write() } catch let e as InputError { return e.description } catch { return "\(error)" }
  return nil
}

@Suite struct PhotoTests {
  @Test func withoutRowsTheWebsDefaults() throws {
    let database = try memoryDatabase()
    let s = try settings(database)
    #expect(s.poses == Photos.defaultPoses && s.frequency == .weekly && s.reminderWeekday == 1 && s.cycleStart == nil)
    // Monday 9.11. with no photos at all: due today, and Tomorrow is offered.
    #expect(try due(database, "2026-11-09") == PhotoDayDue(late: 0, canPostpone: true))
    // Sunday before: still due from Monday 2.11.
    #expect(try due(database, "2026-11-08")?.late == 6)
  }

  @Test func settingsAreCheckedAndKeptAsKeys() throws {
    let database = try memoryDatabase()
    #expect(refused { try database.savePhotoSettings(poses: [" ", "!"], weekday: 1, frequency: .weekly, secondWeekday: 4, cycleStart: nil) } == "Keep at least one pose")
    #expect(refused { try database.savePhotoSettings(poses: ["front"], weekday: 8, frequency: .weekly, secondWeekday: 4, cycleStart: nil) } == "Bad weekday")
    #expect(refused { try database.savePhotoSettings(poses: ["front"], weekday: 3, frequency: .twice, secondWeekday: 3, cycleStart: nil) } == "Pick two different days")
    #expect(refused { try database.savePhotoSettings(poses: ["front"], weekday: 1, frequency: .biweekly, secondWeekday: 4, cycleStart: "2026-11-10") } == "Bad start week")
    #expect(try settingsRows(database) == 0)

    let many = (1...14).map { "Pose \($0)" }
    try database.savePhotoSettings(poses: ["Back", "front", "Front ", "Side left"] + many, weekday: 3, frequency: .biweekly, secondWeekday: 4, cycleStart: "2026-11-09")
    let s = try settings(database)
    #expect(s.poses == ["back", "front", "side_left"] + (1...9).map { "pose_\($0)" })
    #expect(s.frequency == .biweekly && s.reminderWeekday == 3 && s.cycleStart == "2026-11-09")
    // A second change replaces the row.
    try database.savePhotoSettings(poses: ["front"], weekday: 2, frequency: .weekly, secondWeekday: 4, cycleStart: nil)
    #expect(try settingsRows(database) == 1)
    #expect(try settings(database).poses == ["front"])
  }

  @Test func tomorrowAndSkipMoveThePhotoDay() throws {
    let database = try memoryDatabase()
    // Settings saved first: moving the day keeps them.
    try database.savePhotoSettings(poses: ["back"], weekday: 1, frequency: .weekly, secondWeekday: 4, cycleStart: nil)
    #expect(try database.postponePhotoDay(today: "2026-11-09", skip: false))
    #expect(try due(database, "2026-11-09") == nil)
    #expect(try due(database, "2026-11-10") != nil)
    #expect(try settings(database).poses == ["back"])
    #expect(try database.postponePhotoDay(today: "2026-11-10", skip: true))
    #expect(try due(database, "2026-11-10") == nil)
    #expect(try due(database, "2026-11-15") == nil)
    // Nothing due: nothing moves.
    #expect(try !database.postponePhotoDay(today: "2026-11-11", skip: true))
  }

  @Test func switchedOffNothingIsDueAndNoReminderIsSet() throws {
    let database = try memoryDatabase()
    try database.saveShowPhotos(false)
    let s = try settings(database)
    #expect(!s.shown)
    // Due on Monday 9.11. when shown (withoutRowsTheWebsDefaults); off: no card, no reminder, no review row.
    #expect(try due(database, "2026-11-09") == nil)
    #expect(PhotoReminderInputs(settings: s, lastPhotoDay: nil).days(today: "2026-11-09").isEmpty)
    #expect(try database.writer.read { try Readouts.reviewPhotos($0, monday: "2026-11-09") } == nil)
    try database.saveShowPhotos(true)
    #expect(try due(database, "2026-11-09") != nil)
    #expect(!PhotoReminderInputs(settings: try settings(database), lastPhotoDay: nil).days(today: "2026-11-09").isEmpty)
  }

  @Test func deleteRemovesTheRowAndNamesItsFiles() throws {
    let database = try memoryDatabase()
    try database.writer.write { db in
      try insert(
        db, "progress_photos",
        json: """
          [{"id": "p1", "user_id": "00000000-0000-0000-0000-000000000001", "taken_at": "2026-11-09T06:00:00+00:00",
            "day": "2026-11-09", "pose": "front", "path": "u/front/a.jpg", "thumb_path": "u/front/a_thumb.jpg",
            "width": 1200, "height": 1600, "created_at": "2026-11-09T06:00:00+00:00"}]
          """)
    }
    #expect(try database.writer.read { try Readouts.progressPhotos($0) }.map(\.id) == ["p1"])
    #expect(try database.deletePhoto(id: "nope").isEmpty)
    #expect(try database.deletePhoto(id: "p1") == ["u/front/a.jpg", "u/front/a_thumb.jpg"])
    #expect(try database.writer.read { try Readouts.progressPhotos($0) }.isEmpty)
  }
}
