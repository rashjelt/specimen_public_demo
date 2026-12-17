// Blood pressure on Body (batch C, 2026-11-11): a reading logged, changed
// or deleted on the phone. Values are kept as typed, with the moment it was
// logged; BloodPressure.check refuses what the table's checks would.
import Foundation
import GRDB
import HealthCore

// MARK: - What Body shows

public struct BloodPressureRow: Sendable, Equatable, Identifiable {
  public let id: String
  public let measuredAt: Date
  /// As stored, so an edit that keeps the time saves it back unchanged.
  public let measuredAtText: String
  public let systolic: Int
  public let diastolic: Int
  public let pulse: Int?
  public let note: String?

  public var reading: BloodPressure.Reading {
    BloodPressure.Reading(measuredAt: measuredAt, systolic: systolic, diastolic: diastolic, pulse: pulse)
  }
}

public struct BloodPressureHome: Sendable, Equatable {
  /// Newest first.
  public let readings: [BloodPressureRow]
  /// The last notes used, newest first, each once: tap one to use it again,
  /// so the same situation is written the same way.
  public let recentNotes: [String]
}

extension Readouts {
  static func bloodPressure(_ db: Database) throws -> BloodPressureHome {
    let rows = try Row.fetchAll(
      db,
      sql: """
        SELECT id, measured_at, systolic, diastolic, pulse, note
        FROM blood_pressure_readings ORDER BY julianday(measured_at) DESC
        """
    ).compactMap { row -> BloodPressureRow? in
      let at: String = row["measured_at"]
      guard let date = Timestamp.parse(at) else { return nil }
      return BloodPressureRow(
        id: row["id"], measuredAt: date, measuredAtText: at, systolic: row["systolic"], diastolic: row["diastolic"],
        pulse: row["pulse"], note: row["note"])
    }
    var seen = Set<String>()
    let notes = rows.compactMap(\.note).filter { seen.insert($0.lowercased()).inserted }
    return BloodPressureHome(readings: rows, recentNotes: Array(notes.prefix(6)))
  }
}

// MARK: - Local writes

extension LocalDatabase {
  /// Logs a reading. Checked first, so a refusal shows on the form.
  @discardableResult
  public func addBloodPressure(
    systolic: Int, diastolic: Int, pulse: Int?, note: String?, measuredAt: String, now: Date = Date()
  ) throws -> String {
    let typed = try checked(systolic, diastolic, pulse, note)
    let id = UUID().uuidString.lowercased()
    let userId = userId
    try writer.write { db in
      let stamp = Stored.iso(now)
      try db.execute(
        sql: """
          INSERT INTO blood_pressure_readings
            (id, user_id, measured_at, systolic, diastolic, pulse, note, source, created_at, updated_at, change_xid)
          VALUES (?, ?, ?, ?, ?, ?, ?, 'manual', ?, ?, 0)
          """,
        arguments: [id, userId, measuredAt, typed.systolic, typed.diastolic, typed.pulse, typed.note, stamp, stamp])
    }
    return id
  }

  /// Changes a reading's values, time or note.
  public func updateBloodPressure(
    id: String, systolic: Int, diastolic: Int, pulse: Int?, note: String?, measuredAt: String, now: Date = Date()
  ) throws {
    let typed = try checked(systolic, diastolic, pulse, note)
    try writer.write { db in
      try db.execute(
        sql: """
          UPDATE blood_pressure_readings
          SET measured_at = ?, systolic = ?, diastolic = ?, pulse = ?, note = ?, updated_at = ? WHERE id = ?
          """,
        arguments: [measuredAt, typed.systolic, typed.diastolic, typed.pulse, typed.note, Stored.iso(now), id])
    }
  }

  /// Deletes a reading.
  public func deleteBloodPressure(id: String, now: Date = Date()) throws {
    try writer.write { db in
      try db.execute(sql: "DELETE FROM blood_pressure_readings WHERE id = ?", arguments: [id])
    }
  }

  private func checked(_ systolic: Int, _ diastolic: Int, _ pulse: Int?, _ note: String?) throws -> BloodPressure.Typed {
    do {
      return try BloodPressure.check(systolic: systolic, diastolic: diastolic, pulse: pulse, note: note)
    } catch let r as BloodPressure.Refusal {
      throw InputError(description: r.message)
    }
  }
}
