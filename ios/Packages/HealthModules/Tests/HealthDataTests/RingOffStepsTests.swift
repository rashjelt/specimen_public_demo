// A day the ring was off has no steps, not Oura's 0 (the audit's finding 1,
// 2026-12-06), so the night summary's and the dose analysis' next-day
// steps and their 28-day usual leave it out. Worked by hand in
// docs/decisions.md "Audit fixes, wrong numbers step B".
import Foundation
import GRDB
import HealthCore
import Testing

@testable import HealthData

private let user = "00000000-0000-0000-0000-000000000001"
private let now = Date(timeIntervalSince1970: 1_794_086_400)  // 2026-11-07T21:20:00Z = 23:20 in Helsinki
private let offDay = "2026-10-20"

private func json(_ o: Any) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self) }

@Suite struct RingOffStepsTests {
  @Test func aRingOffDayIsLeftOutOfTheUsualSteps() throws {
    let database = try memoryDatabase()
    // The 28 days before 6 Nov (9 Oct–5 Nov): 13 at 6000 steps, 14 at 10000, the ring off on 20 Oct.
    try database.writer.write { db in
      var rows: [[String: Any]] = []
      var tens = 0
      for k in 1...28 {
        let d = FoodDay.addDays("2026-11-06", -k)
        var row: [String: Any] = ["user_id": user, "day": d, "raw": [:], "synced_at": "\(d)T20:00:00+00:00"]
        if d == offDay {
          (row["steps"], row["active_kcal"]) = (0, 0)
        } else {
          let ten = tens < 14
          if ten { tens += 1 }
          (row["steps"], row["active_kcal"]) = (ten ? 10000 : 6000, 400)
        }
        rows.append(row)
      }
      rows.append(["user_id": user, "day": "2026-11-06", "raw": [:], "synced_at": "2026-11-06T20:00:00+00:00", "steps": 9000, "active_kcal": 400])
      try insert(db, "oura_daily", json: json(rows))
    }
    let h = try database.writer.read { try Readouts.health($0, fromDay: "2026-10-01", now: now) }
    let steps = h.stepsByDay
    #expect(steps[offDay] == nil && steps.count == 28)
    let usual = try #require(NightOutcomes.vsUsualDays("2026-11-06", steps, []))
    #expect(usual.normal == 10000 && usual.n == 27)
    // Before: Oura's 0 counted, the median of 28 = (6000 + 10000) / 2.
    var withZero = steps
    withZero[offDay] = 0
    #expect(NightOutcomes.vsUsualDays("2026-11-06", withZero, [])?.normal == 8000)
  }
}
