// The kept Oura records, the history walk and the fetch window: the cases
// lib/oura's oura.test.ts and history.test.ts checked, ported.
import Foundation
import Testing

@testable import HealthCore

@Suite struct OuraDocumentsTests {
  @Test func oneRowPerRecordKeptAsSent() {
    let sleep: OuraRecord = [
      "id": .string("s1"), "day": .string("2026-10-22"), "type": .string("long_sleep"),
      "bedtime_start": .string("2026-10-21T23:10:00+03:00"), "bedtime_end": .string("2026-10-22T07:00:00+03:00"),
      "heart_rate": .object(["items": .array([.number(50), .number(51)])]),
    ]
    #expect(
      OuraDocuments.documents("sleep", [sleep, sleep]) == [
        .init(
          kind: "sleep", ouraId: "s1", day: "2026-10-22", startAt: "2026-10-21T23:10:00+03:00",
          endAt: "2026-10-22T07:00:00+03:00", data: sleep)
      ])
    let workout = OuraDocuments.documents(
      "workout", [["id": .string("w"), "day": .string("2026-10-22"), "start_datetime": .string("a"), "end_datetime": .string("b")]])
    #expect(workout[0].startAt == "a" && workout[0].endAt == "b")
    let rest = OuraDocuments.documents("rest_mode_period", [["id": .string("r"), "start_time": .string("c"), "end_time": .null]])
    #expect(rest[0].startAt == "c" && rest[0].endAt == nil && rest[0].day == nil)
    #expect(OuraDocuments.documents("personal_info", [["age": .number(30)]])[0].ouraId == "personal_info")
  }

  @Test func heartRateOneRowPerHelsinkiDay() {
    let rows = OuraDocuments.heartrateDays([
      ["timestamp": .string("2026-10-22T21:05:00+00:00"), "bpm": .number(60), "source": .string("awake")],  // 00:05 on the 23rd
      ["timestamp": .string("2026-10-22T20:55:00+00:00"), "bpm": .number(58), "source": .string("awake")],
      ["timestamp": .string("2026-10-22T20:50:00+00:00"), "bpm": .number(57), "source": .string("rest")],
      ["timestamp": .string("bad"), "bpm": .number(1)],
    ])
    #expect(rows.map(\.day) == ["2026-10-22", "2026-10-23"])
    let t0 = parseMs("2026-10-22T20:50:00Z")! / 1000
    #expect(
      rows[0].data == [
        "t": .array([.number(t0), .number(t0 + 300)]), "bpm": .array([.number(57), .number(58)]),
        "source": .array([.string("rest"), .string("awake")]),
      ])
    #expect(rows[1].kind == "heartrate_day" && rows[1].ouraId == "2026-10-23")
  }

  @Test func historyInMonthChunksBackToTheRingsFirstDay() {
    #expect(
      OuraDocuments.ringStart([
        ["set_up_at": .string("2024-03-02T10:00:00+00:00")], ["set_up_at": .string("2022-11-20T08:00:00+00:00")], [:],
      ]) == "2022-11-20")
    func chunk(_ from: String?, _ ring: String?) -> [String]? {
      OuraDocuments.nextHistoryChunk(historyFrom: from, today: "2026-10-23", ringFirst: ring).map { [$0.start, $0.end] }
    }
    #expect(chunk(nil, "2022-11-20") == ["2026-09-20", "2026-10-19"])
    #expect(chunk("2026-09-20", "2022-11-20") == ["2026-08-21", "2026-09-19"])
    #expect(chunk("2022-12-01", "2022-11-20") == ["2022-11-20", "2022-11-30"])
    #expect(chunk("2022-11-20", "2022-11-20") == nil)
    #expect(chunk("2026-09-20", nil) == ["2026-08-21", "2026-09-19"])
    // No set-up day: stops at the first Oura ring's year, never 1989.
    #expect(chunk("2015-01-10", nil) == ["2015-01-01", "2015-01-09"])
    #expect(chunk("1989-06-06", nil) == nil)
  }

  @Test func historyDoneOnlyOnAnEmptyReadableMonthWithoutASetUpDay() {
    #expect(!OuraDocuments.historyDone(saved: 120, readable: 12, ringFirst: "2022-11-20"))
    #expect(OuraDocuments.historyDone(saved: 0, readable: 12, ringFirst: nil))
    // Nothing could be read at all: not proof of an empty month.
    #expect(!OuraDocuments.historyDone(saved: 0, readable: 0, ringFirst: nil))
    // A set-up day is known: nextHistoryChunk stops there instead.
    #expect(!OuraDocuments.historyDone(saved: 0, readable: 12, ringFirst: "2022-11-20"))
  }

  /// Days the app wasn't opened are fetched: back to the last fetch's day.
  @Test func fetchWindowReachesTheLastFetch() {
    #expect(OuraDocuments.fetchDays(today: "2026-11-23", lastFetchDay: nil, backfilled: false) == 120)
    #expect(OuraDocuments.fetchDays(today: "2026-11-23", lastFetchDay: "2026-11-23", backfilled: true) == 3)
    #expect(OuraDocuments.fetchDays(today: "2026-11-23", lastFetchDay: "2026-11-21", backfilled: true) == 3)
    #expect(OuraDocuments.fetchDays(today: "2026-11-23", lastFetchDay: "2026-11-13", backfilled: true) == 10)
    #expect(OuraDocuments.fetchDays(today: "2026-03-30", lastFetchDay: "2026-03-20", backfilled: true) == 10)  // over DST
    #expect(OuraDocuments.fetchDays(today: "2026-11-23", lastFetchDay: nil, backfilled: true) == 3)
  }

  @Test func jsonTextSortsKeysAndKeepsWholeNumbers() {
    let v = OuraJSON.object(["b": .number(2), "a": .array([.number(1.5), .null, .bool(true), .string("x")])])
    #expect(v.jsonText == #"{"a":[1.5,null,true,"x"],"b":2}"#)
  }
}
