// What breaks the demo woman's routine over her year (review, 2026-11-29):
// her cycle, two colds, a week away in July, holidays and the days she
// didn't log her food. Made up; drawn from its own seed so her habits'
// draws stay apart from it.
import Foundation
import HealthCore

struct DemoLife {
  /// A week away: no gym, no scale, a lot of walking, food logged every other day.
  var trip: Range<Int> = 0..<0
  var colds: [Range<Int>] = []
  /// Days with food eaten but not logged, answered "Not logged" the next morning.
  var unlogged: Set<Int> = []
  /// Each day's place in her cycle: after ovulation, and in its last 5 days.
  var luteal: [Bool] = []
  var lateLuteal: [Bool] = []

  /// The days marked not logged from Food's menu (`local_day_marks`).
  static let foodMark = 197
  static let foodAndSubstancesMark = 303
  /// A cold's strength on each of its days.
  static let coldCurve = [0.6, 1, 0.8, 0.5, 0.3]

  init(days keys: [String]) {
    var rng = DemoRandom(seed: 0x11FE_0001)
    let n = keys.count
    // Nothing unusual in her last two weeks: Today, her last week and its micronutrients stay plain.
    let lastPlain = n - 15
    if let july = keys.firstIndex(where: { $0.dropFirst(5).hasPrefix("07-") }) {
      let start = july + 4 + rng.int(0...10)
      trip = start..<min(start + 8, lastPlain)
    }
    for window in [(10, 90), (230, 90)] {
      var start = window.0 + rng.int(0...(window.1 - 1))
      if (start - 7..<start + 12).overlaps(trip) { start = trip.upperBound + 10 }
      let cold = start..<min(start + 4 + rng.int(0...1), lastPlain)
      if !cold.isEmpty { colds.append(cold) }
    }
    while unlogged.count < 12 {
      let i = rng.int(5...(lastPlain - 1))
      if !trip.contains(i), i != Self.foodMark, i != Self.foodAndSubstancesMark { unlogged.insert(i) }
    }
    for i in trip where (i - trip.lowerBound) % 2 == 1 { unlogged.insert(i) }
    // A 27–30 day cycle, ovulation 14 days before the next period.
    var start = -rng.int(0...27)
    var length = 28
    for i in 0..<n {
      while i - start >= length {
        start += length
        length = 27 + rng.int(0...3)
      }
      luteal.append(i - start >= length - 14)
      lateLuteal.append(i - start >= length - 5)
    }
  }

  /// That day's cold, 0 (none) to 1 (its worst day).
  func cold(_ i: Int) -> Double {
    guard let c = colds.first(where: { $0.contains(i) }) else { return 0 }
    return Self.coldCurve[min(i - c.lowerBound, Self.coldCurve.count - 1)]
  }

  /// Christmas Day and New Year's Day: no gym.
  static func holiday(_ day: String) -> Bool { day.hasSuffix("-12-25") || day.hasSuffix("-01-01") }

  /// New Year's Eve and Midsummer Eve (the Friday of 19–25 June): a night out.
  static func partyNight(_ day: String, weekday: Int) -> Bool {
    let md = day.suffix(5)
    return md == "12-31" || (weekday == 4 && md >= "06-19" && md <= "06-25")
  }
}
