// Batch C: a blood pressure reading logged, edited and deleted on the
// phone, saved as typed with its logged moment, and Body's readout.
import Foundation
import GRDB
import Testing

@testable import HealthData

private let now = Date(timeIntervalSince1970: 1_794_000_000)

private func read<T>(_ database: LocalDatabase, _ fetch: (Database) throws -> T) throws -> T {
  try database.writer.read(fetch)
}

private func count(_ database: LocalDatabase) throws -> Int {
  try read(database) { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM blood_pressure_readings") ?? 0 }
}

private func serverReading(_ id: String, _ sys: Int, _ dia: Int, at: String = "2026-11-07T05:00:00+00:00", note: String? = nil) -> String {
  let n = note.map { #""\#($0)""# } ?? "null"
  return #"{"id":"\#(id)","user_id":"00000000-0000-0000-0000-000000000001","measured_at":"\#(at)","systolic":\#(sys),"diastolic":\#(dia),"pulse":null,"note":\#(n),"source":"manual","created_at":"\#(at)","updated_at":"\#(at)","change_xid":10}"#
}

private func phone(_ rows: String...) throws -> LocalDatabase {
  let database = try memoryDatabase()
  try database.writer.write { db in try insert(db, "blood_pressure_readings", json: "[\(rows.joined(separator: ","))]") }
  return database
}

@Suite struct BloodPressureDataTests {
  @Test func logsAsTypedWithTheLoggedMoment() throws {
    let database = try memoryDatabase()
    let id = try database.addBloodPressure(
      systolic: 128, diastolic: 82, pulse: 61, note: " fasted ", measuredAt: "2026-11-11T06:40:00.000Z", now: now)
    let row = try #require(try read(database) { try Row.fetchOne($0, sql: "SELECT * FROM blood_pressure_readings") })
    #expect(row["id"] as String == id && row["created_at"] as String == Stored.iso(now))
    #expect(row["systolic"] as Int == 128 && row["pulse"] as Int? == 61 && row["note"] as String? == "fasted")
  }

  @Test func refusesBeforeSaving() throws {
    let database = try memoryDatabase()
    #expect(throws: InputError.self) {
      try database.addBloodPressure(systolic: 80, diastolic: 90, pulse: nil, note: nil, measuredAt: "2026-11-11T06:40:00.000Z")
    }
    #expect(throws: InputError.self) {
      try database.addBloodPressure(systolic: 120, diastolic: 80, pulse: 300, note: nil, measuredAt: "2026-11-11T06:40:00.000Z")
    }
    #expect(try count(database) == 0)
  }

  @Test func anEditKeepsTheIdAndLoggedMoment() throws {
    let database = try memoryDatabase()
    let id = try database.addBloodPressure(
      systolic: 128, diastolic: 82, pulse: nil, note: nil, measuredAt: "2026-11-11T06:40:00.000Z", now: now)
    try database.updateBloodPressure(
      id: id, systolic: 126, diastolic: 80, pulse: 60, note: "fasted", measuredAt: "2026-11-11T06:40:00.000Z",
      now: now.addingTimeInterval(600))
    let row = try #require(try read(database) { try Row.fetchOne($0, sql: "SELECT * FROM blood_pressure_readings") })
    #expect(row["id"] as String == id && row["created_at"] as String == Stored.iso(now))
    #expect(row["systolic"] as Int == 126 && row["pulse"] as Int? == 60 && row["note"] as String? == "fasted")
  }

  @Test func deleteIsGoneAtOnce() throws {
    let database = try phone(serverReading("b1", 130, 85))
    try database.deleteBloodPressure(id: "b1", now: now)
    #expect(try count(database) == 0)
  }

  @Test func bodyShowsItOnlyWhenSwitchedOn() throws {
    let database = try phone(
      serverReading("b1", 130, 85, at: "2026-11-07T05:00:00+00:00", note: "fasted"),
      serverReading("b2", 126, 80, at: "2026-11-08T05:00:00+00:00", note: "Fasted"),
      serverReading("b3", 124, 79, at: "2026-11-09T05:00:00+00:00", note: "after coffee"))
    #expect(try read(database) { try Readouts.body($0) }.bloodPressure == nil)
    try database.saveShowBloodPressure(true, now: now)
    let body = try read(database) { try Readouts.body($0) }
    let bp = try #require(body.bloodPressure)
    #expect(bp.readings.map(\.id) == ["b3", "b2", "b1"])
    // Each note once, newest first, whatever its case.
    #expect(bp.recentNotes == ["after coffee", "Fasted"])
  }
}
