// Specimen settles nights out after each sync (web removal plan step 2): a
// recent night whose resolved end moved queues settle_night with the
// server's arguments and re-days its food on the phone; once only, never a
// night still on or older than 48 h.
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
private func at(_ iso: String) -> Date { Timestamp.parse(iso)! }

/// A night out from 22:00 Helsinki on 7.11. (20:00Z; its 04:00 is
/// 2026-11-08T02:00Z), a beer at 23:00, and breakfast at 08:00 left on the
/// night's day (as an end that wasn't known yet leaves it).
private func night(endAt: String? = nil, endSource: String? = nil, sleepAt: String? = nil) throws -> LocalDatabase {
  let database = try memoryDatabase()
  try database.writer.write { db in
    try insert(
      db, "nights",
      json: #"""
        [{"id":"n1","user_id":"\#(user)","day":"2026-11-07","started_at":"2026-11-07T20:00:00+00:00","ended_at":null,
          "resumed_at":null,"end_at":\#(endAt.map { "\"\($0)\"" } ?? "null"),
          "end_source":\#(endSource.map { "\"\($0)\"" } ?? "null"),"confirmed_at":null,"no_sleep":false,
          "created_at":"2026-11-07T20:00:00+00:00"}]
        """#)
    try insert(
      db, "food_entries",
      json: #"""
        [{"id":"beer","user_id":"\#(user)","day":"2026-11-07","name":"Beer","eaten_at":"2026-11-07T21:00:00+00:00",
          "created_at":"2026-11-07T21:00:00+00:00"},
         {"id":"breakfast","user_id":"\#(user)","day":"2026-11-07","name":"Breakfast","eaten_at":"2026-11-08T06:00:00+00:00",
          "created_at":"2026-11-08T06:00:00+00:00"}]
        """#)
    if let sleepAt {
      try insert(
        db, "oura_daily",
        json: #"""
          [{"user_id":"\#(user)","day":"2026-11-08","latency_s":600,"bedtime_start":"\#(sleepAt)",
            "bedtime_end":"2026-11-08T06:00:00+00:00","raw":{},"synced_at":"2026-11-08T07:00:00+00:00"}]
          """#)
    }
  }
  return database
}

private func row(_ database: LocalDatabase) throws -> (endAt: String?, source: String?, breakfastDay: String?) {
  try database.writer.read { db in
    let r = try #require(try Row.fetchOne(db, sql: "SELECT end_at, end_source FROM nights WHERE id = 'n1'"))
    let day = try String.fetchOne(db, sql: "SELECT day FROM food_entries WHERE id = 'breakfast'")
    return (r["end_at"], r["end_source"], day)
  }
}

@Suite struct NightSettlingTests {
  @Test func threeHoursWithoutALogSettlesOnce() throws {
    let database = try night()
    let now = at("2026-11-08T08:00:00Z")
    #expect(try database.settleRecentNights(now: now) == 1)
    let r = try row(database)
    #expect(r.source == "auto" && r.endAt.flatMap(parseMs) == parseMs("2026-11-08T00:00:00Z"))
    #expect(r.breakfastDay == "2026-11-08")
    // The night now has the resolved end: nothing more to settle.
    #expect(try database.settleRecentNights(now: now.addingTimeInterval(60)) == 0)
  }

  @Test func theSleepArrivingMovesAnAutoEnd() throws {
    // Settled by the 3 h rule, then Oura's night came: asleep 01:10 Helsinki.
    let database = try night(endAt: "2026-11-08T00:00:00+00:00", endSource: "auto", sleepAt: "2026-11-07T23:00:00+00:00")
    #expect(try database.settleRecentNights(now: at("2026-11-08T08:00:00Z")) == 1)
    let r = try row(database)
    #expect(r.source == "sleep" && r.endAt.flatMap(parseMs) == parseMs("2026-11-07T23:10:00Z"))
  }

  @Test func leavesAMatchingEndANightStillOnAndOldNights() throws {
    // Stored as the server would write it (+00:00): the same instant.
    let settled = try night(endAt: "2026-11-08T00:00:00+00:00", endSource: "auto")
    #expect(try settled.settleRecentNights(now: at("2026-11-08T08:00:00Z")) == 0)
    // Still on: 3 h after the beer hasn't passed.
    let on = try night()
    #expect(try on.settleRecentNights(now: at("2026-11-07T23:30:00Z")) == 0)
    // Started over 48 h ago: left as it is, as the server did.
    let old = try night()
    #expect(try old.settleRecentNights(now: at("2026-11-09T20:00:01Z")) == 0)
  }
}
