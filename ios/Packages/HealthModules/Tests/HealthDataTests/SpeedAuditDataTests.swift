// The speed audit's database changes (2026-11-12) give what the code
// they replaced gave: each test keeps the old version as the reference.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

@Suite struct SpeedAuditDataTests {
  /// The old gymSessions: every set ever, then the window's sessions.
  static func oldGymSessions(_ db: Database, fromIso: String) throws -> [GymSession] {
    var sets: [String: [Row]] = [:]
    for r in try Row.fetchAll(db, sql: "SELECT session_id, reps, weight_kg, is_warmup, done_at FROM sets") {
      sets[r["session_id"], default: []].append(r)
    }
    return try Row.fetchAll(
      db,
      sql: "SELECT id, performed_at, started_at, finished_at FROM workout_sessions WHERE julianday(performed_at) >= julianday(?)",
      arguments: [fromIso]
    ).compactMap { s in
      let list = sets[s["id"] as String] ?? []
      // Sets by kind since 2026-12-07 (in place of the volume); every set
      // here is a bench press, an upper set.
      let warmups = list.filter { $0["is_warmup"] as Bool }.count
      let sets = GymSets(upper: list.count - warmups, upperWarmup: warmups)
      // The gym window since Apple Health step 2 (2026-11-18), with its
      // workout's id since 2026-11-21.
      var g = GymWindow.session(
        startTap: s["performed_at"], ticks: list.compactMap { $0["done_at"] as String? }, done: s["finished_at"],
        storedStart: s["started_at"], sets: sets)
      g?.id = s["id"]
      return g
    }
  }

  @Test func gymSessionsOnlyReadTheWindowsSetsAndGiveTheSame() throws {
    let database = try memoryDatabase()
    let user = "00000000-0000-0000-0000-000000000001"
    try database.writer.write { db in
      // 60 sessions over 60 days, some with a start or finish, sets
      // inserted out of session order (as edits leave them).
      var sessions: [String] = []
      var sets: [String] = []
      for i in 0..<60 {
        let day = FoodDay.addDays("2026-09-01", i)
        let started = i % 3 == 0 ? #","started_at":"\#(day)T06:00:00+00:00""# : ""
        let finished = i % 4 == 0 ? #","finished_at":"\#(day)T07:10:00+00:00""# : ""
        sessions.append(
          #"{"id":"s\#(i)","user_id":"\#(user)","performed_at":"\#(day)T06:00:00+00:00","created_at":"\#(day)T06:00:00+00:00"\#(started)\#(finished)}"#
        )
      }
      for k in 0..<400 {
        let i = (k * 37) % 60
        let day = FoodDay.addDays("2026-09-01", i)
        let done = k % 5 == 0 ? "" : #","done_at":"\#(day)T06:\#(String(format: "%02d", 10 + k % 50)):00+00:00""#
        sets.append(
          #"{"id":"x\#(k)","user_id":"\#(user)","session_id":"s\#(i)","exercise_id":"bench","position":\#(k),"reps":\#(1 + k % 12),"weight_kg":\#(Double(k % 41) * 2.5 + 0.1),"is_warmup":\#(k % 7 == 0),"created_at":"\#(day)T06:00:00+00:00"\#(done)}"#
        )
      }
      try insert(
        db, "exercises",
        json: #"[{"id":"bench","user_id":"\#(user)","name":"Bench Press","muscle_group":"Chest","equipment":"Barbell","is_dumbbell":false,"increment_kg":2.5,"created_at":"2026-08-01T00:00:00+00:00","rest_seconds":90}]"#)
      try insert(db, "workout_sessions", json: "[\(sessions.joined(separator: ","))]")
      try insert(db, "sets", json: "[\(sets.joined(separator: ","))]")
    }
    try database.writer.read { db in
      for from in ["2026-08-01T00:00:00+00:00", "2026-09-20T00:00:00+00:00", "2026-10-25T12:00:00+03:00", "2027-01-01T00:00:00Z"] {
        let new = try Readouts.gymSessions(db, fromIso: from)
        #expect(new == (try Self.oldGymSessions(db, fromIso: from)))
      }
      #expect(try Readouts.gymSessions(db, fromIso: "2026-08-01T00:00:00+00:00").count > 20)
    }
  }
}
