// Stored timestamps to milliseconds and back without Foundation's ISO 8601
// formatter, which was most of every readout's time on a year of data
// (the speed audit, 2026-11-12). Only the exact shapes the database holds
// take the fast path ("2026-11-08T10:00:00.123456+00:00", "…Z"), each
// field range-checked; anything else goes to the formatter as before.
// FastTimeTests compares both on many values, so the numbers are the same.
import Foundation

enum FastTime {
  /// Days since 1970-01-01 of a proleptic Gregorian date (Howard Hinnant's days_from_civil).
  static func days(_ y: Int, _ m: Int, _ d: Int) -> Int {
    let y = m <= 2 ? y - 1 : y
    let era = (y >= 0 ? y : y - 399) / 400
    let yoe = y - era * 400
    let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
    return era * 146_097 + doe - 719_468
  }

  /// The date of a day count since 1970-01-01 (civil_from_days).
  static func civil(_ z: Int) -> (y: Int, m: Int, d: Int) {
    let z = z + 719_468
    let era = (z >= 0 ? z : z - 146_096) / 146_097
    let doe = z - era * 146_097
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
    let mp = (5 * doy + 2) / 153
    let d = doy - (153 * mp + 2) / 5 + 1
    let m = mp < 10 ? mp + 3 : mp - 9
    return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
  }

  static func daysInMonth(_ y: Int, _ m: Int) -> Int {
    switch m {
    case 2: return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 ? 29 : 28
    case 4, 6, 9, 11: return 30
    default: return 31
    }
  }

  /// ms since 1970 of "YYYY-MM-DDTHH:MM:SS[.f…](Z|±HH:MM)", the fraction
  /// cut to milliseconds as Timestamp.parse does; nil for any other shape.
  static func parseMs(_ s: String) -> Double? {
    var s = s
    return s.withUTF8 { b -> Double? in
      let n = b.count
      guard n >= 20 else { return nil }
      func digit(_ i: Int) -> Int? {
        let c = Int(b[i]) - 48
        return c >= 0 && c <= 9 ? c : nil
      }
      func num(_ i: Int, _ len: Int) -> Int? {
        var v = 0
        for k in i..<(i + len) {
          guard let x = digit(k) else { return nil }
          v = v * 10 + x
        }
        return v
      }
      guard b[4] == 45, b[7] == 45, b[10] == 84, b[13] == 58, b[16] == 58,  // - - T : :
        let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2), let h = num(11, 2), let mi = num(14, 2), let sec = num(17, 2),
        y >= 1900, y <= 2999, mo >= 1, mo <= 12, d >= 1, d <= daysInMonth(y, mo), h <= 23, mi <= 59, sec <= 59
      else { return nil }
      var i = 19
      var milli = 0
      if b[i] == 46 {  // .
        i += 1
        var count = 0
        while i < n, let x = digit(i) {
          if count < 3 { milli = milli * 10 + x }
          count += 1
          i += 1
        }
        guard count > 0 else { return nil }
        for _ in 0..<max(0, 3 - count) { milli *= 10 }
      }
      var offset = 0
      if i == n - 1 && b[i] == 90 {  // Z
        offset = 0
      } else if i == n - 6, b[i] == 43 || b[i] == 45, b[i + 3] == 58, let oh = num(i + 1, 2), let om = num(i + 4, 2), oh <= 14,
        om <= 59
      {
        offset = (b[i] == 45 ? -1 : 1) * (oh * 60 + om)
      } else {
        return nil
      }
      let seconds = days(y, mo, d) * 86_400 + h * 3600 + mi * 60 + sec - offset * 60
      return Double(seconds * 1000 + milli)
    }
  }

  /// `a <= b` for dates without `Date.<=` (and never `Date.>=`): the iOS
  /// 27.2 SDK calls a Foundation function for those on iOS 27+, and an
  /// iOS 27.2 beta lacks it, so the call jumped to address 0
  /// and Specimen crashed on launch (2026-11-13). `<` and `>` are safe.
  @inline(__always) static func notAfter(_ a: Date, _ b: Date) -> Bool { !(b < a) }

  /// `new Date(ms).toISOString()` for whole ms in years 1900–2999; nil otherwise.
  static func isoString(wholeMs: Int64) -> String? {
    guard wholeMs >= -2_208_988_800_000, wholeMs < 32_503_680_000_000 else { return nil }
    let ms = Int(wholeMs)
    let dayCount = ms >= 0 ? ms / 86_400_000 : (ms - 86_399_999) / 86_400_000
    let rest = ms - dayCount * 86_400_000
    let (y, m, d) = civil(dayCount)
    func pad(_ v: Int, _ w: Int) -> String {
      let s = String(v)
      return s.count >= w ? s : String(repeating: "0", count: w - s.count) + s
    }
    return
      "\(pad(y, 4))-\(pad(m, 2))-\(pad(d, 2))T\(pad(rest / 3_600_000, 2)):\(pad(rest / 60_000 % 60, 2)):\(pad(rest / 1000 % 60, 2)).\(pad(rest % 1000, 3))Z"
  }
}
