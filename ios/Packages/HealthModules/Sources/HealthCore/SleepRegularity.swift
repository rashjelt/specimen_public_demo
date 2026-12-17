// Insights' sleep regularity: the spread of sleep onset and wake time over
// 14 nights in Huang 2020's bands, with occasional late nights left out.
// Checked by InsightsFixtureTests.
import Foundation

// MARK: - Sleep regularity & SRI

public enum SdBand: String, Sendable, Codable {
  case le30 = "≤ 30 min"
  case b31_60 = "31–60 min"
  case b61_90 = "61–90 min"
  case gt90 = "> 90 min"
}

public struct Regularity: Sendable, Equatable {
  public struct LateNight: Sendable, Equatable {
    public let day: String
    public let bedtimeStart: String
    public let bedtimeEnd: String
    /// When sleep began (`Night.onset`, else the bedtime start).
    public let onset: String
  }
  public let nights: Int
  /// Spread of sleep onset (minutes, SD) over the nights kept.
  public let onsetSd: Double
  public let wakeSd: Double
  public let band: SdBand
  public let onsetSdAll: Double
  public let wakeSdAll: Double
  /// Mean bedtime start of the nights kept (As needed's late-dose lines count back from it).
  public let avgBed: Double
  public let avgOnset: Double
  public let avgWake: Double
  public let lateNights: [LateNight]
  public let lateNightsFrequent: Bool
}

public enum SleepRegularity {
  public static let windowDays = 14  // science: decisions.md 2026-11-22
  public static let minNights = 7  // science: decisions.md 2026-12-06
  public static let offMin = 180.0  // science: decisions.md 2026-12-06
  public static let occasionalShare = 0.25  // science: decisions.md 2026-11-22

  /// Bedtime as minutes from midnight (23:30 → −30, 00:30 → +30).
  public static func bedMinutes(_ iso: String, timeZone: TimeZone = FoodDay.timeZone) -> Double? {
    FoodDay.localMinutes(iso, timeZone: timeZone).map { $0 >= 720 ? $0 - 1440 : $0 }
  }

  /// Huang 2020: upper edges, in minutes of SD, of the first three bands.
  public static let sdBandsMin = (30.0, 60.0, 90.0)  // science: decisions.md 2026-11-22

  public static func sdBand(_ sdMin: Double) -> SdBand {
    if sdMin <= sdBandsMin.0 { return .le30 }
    if sdMin <= sdBandsMin.1 { return .b31_60 }
    if sdMin <= sdBandsMin.2 { return .b61_90 }
    return .gt90
  }

  public static func compute(
    _ nights: [Night], today: String, timeZone: TimeZone = FoodDay.timeZone
  ) -> Regularity? {
    let from = FoodDay.addDays(today, -windowDays + 1)
    struct Entry {
      let idx: Int
      let n: Night
      let onsetIso: String
      let onset: Double
      let bed: Double
      let wake: Double
    }
    // Sleep onset as Huang 2020; a night without one (the web fixture's) falls back to its bedtime start.
    let list = nights.enumerated().compactMap { idx, n -> Entry? in
      guard n.day >= from, n.day <= today, let bs = n.bedtimeStart, let be = n.bedtimeEnd,
        let bed = bedMinutes(bs, timeZone: timeZone), let wake = FoodDay.localMinutes(be, timeZone: timeZone)
      else { return nil }
      let onsetIso = n.onset ?? bs
      guard let onset = bedMinutes(onsetIso, timeZone: timeZone) else { return nil }
      return Entry(idx: idx, n: n, onsetIso: onsetIso, onset: onset, bed: bed, wake: wake)
    }
    guard list.count >= minNights else { return nil }
    let mOnset = Stats.median(list.map(\.onset))!
    let mWake = Stats.median(list.map(\.wake))!
    let off = list.filter { abs($0.onset - mOnset) > offMin || abs($0.wake - mWake) > offMin }
    let offIds = Set(off.map(\.idx))
    let frequent = Double(off.count) > Double(list.count) * occasionalShare
    let typical = frequent ? list : list.filter { !offIds.contains($0.idx) }
    let onsetSd = Stats.sd(typical.map(\.onset))
    return Regularity(
      nights: list.count,
      onsetSd: onsetSd,
      wakeSd: Stats.sd(typical.map(\.wake)),
      band: sdBand(onsetSd),
      onsetSdAll: Stats.sd(list.map(\.onset)),
      wakeSdAll: Stats.sd(list.map(\.wake)),
      avgBed: Stats.mean(typical.map(\.bed))!,
      avgOnset: Stats.mean(typical.map(\.onset))!,
      avgWake: Stats.mean(typical.map(\.wake))!,
      lateNights: off.map {
        .init(day: $0.n.day, bedtimeStart: $0.n.bedtimeStart!, bedtimeEnd: $0.n.bedtimeEnd!, onset: $0.onsetIso)
      },
      lateNightsFrequent: frequent)
  }

}
