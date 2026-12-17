// Step 5b's fixed answers (ios/Fixtures/web-logic.json → routine): the AM/PM
// circles (a Daily tick fills AM), what each list shows today with skips
// and schedules, As needed counts, placements, due days for every X days,
// the coming days to pack, which list Today shows, and a supplement food's
// dose ↔ per 100 g.
import Foundation
import Testing

@testable import HealthCore

private struct File: Decodable {
  let routine: R
  static let shared: File = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url))
  }()
}

private func close(_ a: Double?, _ b: Double?) -> Bool {
  switch (a, b) {
  case (nil, nil): return true
  case (let x?, let y?): return abs(x - y) <= 1e-9 * max(1, abs(y))
  default: return false
  }
}

private struct JRef: Decodable {
  let productId: String?
  let foodId: String?
  var ref: ItemRef { ItemRef(productId: productId, foodId: foodId) }
}

private struct JItem: Decodable, Equatable {
  let id: String
  let routine: String
  let position: Int
  let productId: String?
  let foodId: String?
  var item: RoutineItem { RoutineItem(id: id, routine: routine, position: position, ref: ItemRef(productId: productId, foodId: foodId)) }
  init(id: String, routine: String, position: Int, productId: String?, foodId: String?) {
    self.id = id
    self.routine = routine
    self.position = position
    self.productId = productId
    self.foodId = foodId
  }
  init(_ i: RoutineItem) { self.init(id: i.id, routine: i.routine, position: i.position, productId: i.ref.productId, foodId: i.ref.foodId) }
}

private struct JLog: Decodable {
  let id: String
  let kind: String
  let routine: String?
  let day: String
  let at: String
  let productId: String?
  let foodIds: [String]
  let doses: Double
  var log: RoutineLog {
    RoutineLog(
      id: id, kind: RoutineLog.Kind(rawValue: kind)!, routine: routine, day: day, at: at, productId: productId, foodIds: foodIds,
      doses: doses)
  }
}

private struct JSchedule: Decodable {
  let productId: String?
  let foodId: String?
  let everyDays: Double
  let startDay: String
}

private struct JSkip: Decodable {
  let id: String
  let productId: String?
  let foodId: String?
  let routine: String
  let day: String
}

private struct JDose: Decodable {
  let weightG: Double
  let kcal, protein, carbs, fat: Double
  let micros: [Micro]
  var label: DoseLabel { DoseLabel(weightG: weightG, kcal: kcal, protein: protein, carbs: carbs, fat: fat, micros: micros) }
}

private struct JPer100: Decodable {
  let serving, kcal_100g, protein_100g, carbs_100g, fat_100g: Double
  let micros: [Micro]
}

private struct R: Decodable {
  struct ListOf: Decodable { let routine: String; let ids: [String] }
  struct Today: Decodable { let routine: String; let open, skipped, notDue: [String]; let done: Bool }
  struct Count: Decodable { let productId: String?; let foodId: String?; let count: Double; let tick: String? }
  struct PlacementOf: Decodable { let productId: String?; let foodId: String?; let out: String }
  struct Place: Decodable { let productId: String?; let foodId: String?; let placement: String; let out: [String: [JItem]] }
  struct Due: Decodable {
    struct Next: Decodable { let day: String; let out: String? }
    let every: Double
    let days: [Bool]
    let next: [Next]
  }
  struct Coming: Decodable {
    struct Day: Decodable { let day: String; let am, pm: [String] }
    struct Pack: Decodable { let productId: String?; let foodId: String?; let doses: Int }
    let days: [Day]
    let pack: [Pack]
  }
  struct Now: Decodable { let at: Double; let foodDay: String; let amUntil: Double?; let pmFrom: Double?; let out: String? }
  struct PerDose: Decodable { let `in`: JDose; let out: JPer100; let back: JDose }

  let items: [JItem]
  let logs: [JLog]
  let schedules: [JSchedule]
  let skips: [JSkip]
  let day: String
  let listOf: [ListOf]
  let ticks: [String: String?]
  let ticksNextDay: [String: String?]
  let today: [Today]
  let asNeeded: [JRef]
  let asNeededCounts: [Count]
  let placementOf: [PlacementOf]
  let placeItem: [Place]
  let withItem: [JItem]
  let withoutItem: [JItem]
  let due: [Due]
  let coming: Coming
  let now: [Now]
  let perDose: [PerDose]
}

fileprivate let r = File.shared.routine
fileprivate let items = r.items.map(\.item)
fileprivate let logs = r.logs.map(\.log)
fileprivate let schedules = r.schedules.enumerated().map { k, s in
  Schedule(id: "s\(k)", ref: ItemRef(productId: s.productId, foodId: s.foodId), everyDays: s.everyDays, startDay: s.startDay)
}
fileprivate let skips = r.skips.map { RoutineSkip(id: $0.id, ref: ItemRef(productId: $0.productId, foodId: $0.foodId), routine: $0.routine, day: $0.day) }

private func micros(_ a: [Micro], _ b: [Micro]) -> Bool {
  a.count == b.count && zip(a, b).allSatisfy { $0.key == $1.key && $0.unit == $1.unit && close($0.amount, $1.amount) }
}

@Suite struct RoutineFixtureTests {
  @Test func listsAndCircles() {
    for c in r.listOf { #expect(Routine.listOf(items, c.routine).map(\.id) == c.ids, "\(c.routine)") }
    let ticks = Routine.ticks(items, logs, day: r.day)
    for (id, want) in r.ticks { #expect(ticks[id]?.id == want, "\(id)") }
    let next = Routine.ticks(items, logs, day: "2026-10-26")
    for (id, want) in r.ticksNextDay { #expect(next[id]?.id == want, "\(id)") }
    for c in r.today {
      let t = Routine.listToday(Routine.listOf(items, c.routine), ticks: ticks, skips: skips, schedules: schedules, day: r.day)
      #expect(t.open.map(\.id) == c.open, "\(c.routine) open")
      #expect(t.skipped.map(\.id) == c.skipped, "\(c.routine) skipped")
      #expect(t.notDue.map(\.id) == c.notDue, "\(c.routine) notDue")
      #expect(t.done == c.done, "\(c.routine) done")
    }
  }

  @Test func asNeeded() {
    let all: [ItemRef] = [.product("vitd"), .product("ibuprofen"), .food("fishoil"), .product("melatonin"), .food("gummy")]
    #expect(Routine.asNeeded(all, items) == r.asNeeded.map(\.ref))
    for c in r.asNeededCounts {
      let ref = ItemRef(productId: c.productId, foodId: c.foodId)
      #expect(Routine.asNeededCount(logs, ref, day: r.day) == c.count, "\(ref.key)")
      #expect(Routine.asNeededTick(logs, ref, day: r.day)?.id == c.tick, "\(ref.key)")
    }
  }

  @Test func placements() {
    for c in r.placementOf {
      #expect(Routine.placementOf(items, ItemRef(productId: c.productId, foodId: c.foodId)).rawValue == c.out)
    }
    for c in r.placeItem {
      var n = 0
      let out = Routine.placeItem(items, ItemRef(productId: c.productId, foodId: c.foodId), Placement(rawValue: c.placement)!) {
        n += 1
        return "new\(n)"
      }
      #expect(out.mapValues { $0.map(JItem.init) } == c.out, "\(c.placement) \(c.productId ?? c.foodId ?? "")")
    }
    #expect(Routine.withItem(items, "pm", .product("vitd"), id: "x1").map(JItem.init) == r.withItem)
    #expect(Routine.withoutItem(items, "am", id: "a1").map(JItem.init) == r.withoutItem)
  }

  @Test func dueDaysAndPacking() {
    for c in r.due {
      let s = Schedule(id: "x", ref: .product("x"), everyDays: c.every, startDay: "2026-10-20")
      let days = (0..<c.days.count).map { Routine.isDue(s, day: FoodDay.addDays("2026-10-18", $0)) }
      #expect(days == c.days, "every \(c.every)")
      for n in c.next { #expect(Routine.nextDue(s, from: n.day) == n.out, "every \(c.every) from \(n.day)") }
    }
    let days = Routine.comingDays(items, schedules, from: "2026-10-26", days: 7)
    #expect(days.map(\.day) == r.coming.days.map(\.day))
    #expect(days.map { $0.am.map(\.id) } == r.coming.days.map(\.am))
    #expect(days.map { $0.pm.map(\.id) } == r.coming.days.map(\.pm))
    let pack = Routine.dosesToPack(days)
    #expect(pack.map(\.ref.key) == r.coming.pack.map { $0.productId ?? $0.foodId ?? "" })
    #expect(pack.map(\.doses) == r.coming.pack.map(\.doses))
  }

  @Test func whichListTodayShows() {
    for c in r.now {
      #expect(Routine.now(c.at, foodDay: c.foodDay, amUntil: c.amUntil, pmFrom: c.pmFrom) == c.out, "\(isoString(ms: c.at))")
    }
  }

  @Test func supplementFoodPerDose() {
    for c in r.perDose {
      let p = c.in.label.per100
      #expect(close(p.serving, c.out.serving))
      #expect(close(p.kcal, c.out.kcal_100g))
      #expect(close(p.protein, c.out.protein_100g))
      #expect(close(p.carbs, c.out.carbs_100g))
      #expect(close(p.fat, c.out.fat_100g))
      #expect(micros(p.micros, c.out.micros))
      let back = DoseLabel.of(
        kcal100: c.out.kcal_100g, protein100: c.out.protein_100g, carbs100: c.out.carbs_100g, fat100: c.out.fat_100g,
        micros: c.out.micros, weightG: c.out.serving)
      #expect(close(back.kcal, c.back.kcal) && close(back.fat, c.back.fat) && close(back.weightG, c.back.weightG))
      #expect(micros(back.micros, c.back.micros))
    }
  }

  @Test func everyXDaysAsTyped() {
    #expect(Routine.everyDays(typed: "3,5") == 3.5)
    #expect(Routine.everyDays(typed: "2.25") == 2.25)
    #expect(Routine.everyDays(typed: "1.4") == nil)
    #expect(Routine.everyDays(typed: "60") == 60)
    #expect(Routine.everyDays(typed: "61") == nil)
    #expect(Routine.everyDays(typed: "x") == nil)
  }
}
