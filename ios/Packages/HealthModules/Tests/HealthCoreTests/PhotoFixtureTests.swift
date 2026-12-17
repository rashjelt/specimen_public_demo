// Step 8b's fixed answers (ios/Fixtures/web-logic.json → photos): pose
// names, crop and resize sizes, storage paths, the photo-day schedule,
// due / Tomorrow / Skip, and Compare's default pair.
import Foundation
import Testing

@testable import HealthCore

private struct File: Decodable {
  let photos: P
  static let shared: File = {
    let url = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Fixtures/web-logic.json")
    return try! JSONDecoder().decode(File.self, from: Data(contentsOf: url))
  }()
}

private struct P: Decodable {
  struct Name: Decodable { let name, key, label: String }
  struct WH: Decodable { let w, h: Int }
  struct Crop: Decodable { let sx, sy, sw, sh: Int }
  struct SizeCase: Decodable {
    let w, h: Int
    let crop: Crop
    let full, thumb: WH
  }
  struct PathOut: Decodable { let path, thumbPath: String }
  struct PathCase: Decodable {
    let user, pose, takenAt, rand: String
    let out: PathOut
  }
  struct S: Decodable {
    let frequency: Photos.Frequency
    let weekday, second: Int
    let start: String
    var schedule: Photos.Schedule { .init(frequency: frequency, weekday: weekday, second: second, start: start) }
  }
  struct Day: Decodable {
    let day: String
    let isPhotoDay: Bool
    let previous, next: String
    let weekHas: Bool
  }
  struct ScheduleCase: Decodable {
    let s: S
    let days: [Day]
  }
  struct Row: Decodable {
    let reminder_weekday: Int
    let frequency: Photos.Frequency
    let second_weekday: Int
    let cycle_start: String?
  }
  struct FromRow: Decodable {
    let row: Row
    let out: S
  }
  struct Due: Decodable {
    let schedule: Int
    let today: String
    let last: String?
    let postponed: Photos.Postpone?
    let due: Int?
    let postpone: Photos.Postpone?
    let skip: Photos.Postpone?
  }
  struct PairOut: Decodable { let before, after: String }
  struct Pair: Decodable {
    let days: [String]
    let out: PairOut?
  }
  let names: [Name]
  let sizes: [SizeCase]
  let paths: [PathCase]
  let schedules: [ScheduleCase]
  let fromRow: [FromRow]
  let due: [Due]
  let pairs: [Pair]
}

@Suite struct PhotoFixtureTests {
  fileprivate let p = File.shared.photos

  @Test func poseKeysAndLabelsMatch() {
    #expect(p.names.count >= 10)
    for c in p.names {
      #expect(Photos.poseKey(c.name) == c.key, "\(c.name)")
      #expect(Photos.poseLabel(c.name) == c.label, "\(c.name)")
    }
  }

  @Test func sizesAndPathsMatch() {
    for c in p.sizes {
      let crop = Photos.centerCrop(c.w, c.h)
      #expect(crop == .init(sx: c.crop.sx, sy: c.crop.sy, sw: c.crop.sw, sh: c.crop.sh), "\(c.w)×\(c.h)")
      #expect(Photos.fitWithin(c.w, c.h, 1600) == .init(w: c.full.w, h: c.full.h), "\(c.w)×\(c.h)")
      #expect(Photos.fitWithin(c.w, c.h, 360) == .init(w: c.thumb.w, h: c.thumb.h), "\(c.w)×\(c.h)")
    }
    for c in p.paths {
      let out = Photos.paths(userId: c.user, pose: c.pose, takenAt: c.takenAt, rand: c.rand)
      #expect(out.path == c.out.path && out.thumbPath == c.out.thumbPath, "\(c.pose)")
    }
  }

  @Test func scheduleMatches() {
    #expect(p.schedules.count == 7)
    for c in p.schedules {
      let s = c.s.schedule
      for d in c.days {
        #expect(Photos.isPhotoDay(d.day, s) == d.isPhotoDay, "\(c.s.frequency) \(d.day)")
        #expect(Photos.previousPhotoDay(d.day, s) == d.previous, "\(c.s.frequency) \(d.day)")
        #expect(Photos.nextPhotoDay(d.day, s) == d.next, "\(c.s.frequency) \(d.day)")
        #expect(Photos.hasPhotoDay(inWeek: FoodDay.weekStart(d.day), s) == d.weekHas, "\(c.s.frequency) \(d.day)")
      }
    }
    for c in p.fromRow {
      let s = Photos.Schedule(
        weekday: c.row.reminder_weekday, frequency: c.row.frequency, second: c.row.second_weekday, cycleStart: c.row.cycle_start)
      #expect(s == c.out.schedule)
    }
  }

  @Test func dueTomorrowAndSkipMatch() {
    #expect(p.due.count > 500)
    #expect(p.due.contains { $0.postpone != nil } && p.due.contains { $0.due == nil })
    for c in p.due {
      let s = p.schedules[c.schedule].s.schedule
      let label = "\(c.schedule) \(c.today) \(c.last ?? "-") \(String(describing: c.postponed))"
      #expect(Photos.due(lastPhotoDay: c.last, today: c.today, s, postponed: c.postponed) == c.due, "\(label)")
      #expect(Photos.postpone(lastPhotoDay: c.last, today: c.today, s, postponed: c.postponed) == c.postpone, "\(label)")
      #expect(Photos.skip(lastPhotoDay: c.last, today: c.today, s, postponed: c.postponed) == c.skip, "\(label)")
    }
  }

  @Test func defaultPairMatches() {
    for c in p.pairs {
      let ids = c.days.enumerated().map { (id: "p\($0.offset)", day: $0.element) }
      let out = Photos.defaultPair(ids) { $0.day }
      #expect(out?.before.id == c.out?.before && out?.after.id == c.out?.after, "\(c.days)")
    }
  }
}
