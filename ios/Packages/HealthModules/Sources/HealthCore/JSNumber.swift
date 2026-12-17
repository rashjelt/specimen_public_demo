// JavaScript's number rules, where Swift's differ (docs/ios-native-plan.md →
// Known traps). Every ported function rounds with these, never with Swift's
// `.rounded()` or NumberFormatter, so the phone prints what the fixtures expect.
import Foundation

/// `Math.round`: halves go up (toward +∞), so −2.5 → −2 where Swift's
/// `.rounded()` gives −3; a negative number that rounds to zero is −0, as
/// in JavaScript (Intl prints it as "−0").
public func jsRound(_ x: Double) -> Double {
  guard x.isFinite else { return x }
  let down = x.rounded(.down)
  let r = x - down >= 0.5 ? down + 1 : down
  return r == 0 && x.sign == .minus ? -0.0 : r
}

/// `String(x)` for the numbers the app types and shows: whole numbers
/// without ".0" (JavaScript prints 100, Swift 100.0), others in their
/// shortest form, which both print the same below 1e21.
public func jsString(_ x: Double) -> String {
  if x.isNaN { return "NaN" }
  if x == 0 { return "0" }
  if x == x.rounded(.towardZero), abs(x) < 9e15 { return String(Int64(x)) }
  let s = "\(x)"
  guard s.contains("e") else { return s }
  // Swift writes 1e-05 where JavaScript writes 0.00001 (from 1e-6 on, both use an exponent).
  let digits = DecimalDigits(abs(x))
  let sign = x < 0 ? "-" : ""
  if digits.point <= 0, digits.point > -6 {
    return sign + "0." + String(repeating: "0", count: -digits.point) + digits.digits.map(String.init).joined()
  }
  return s.replacingOccurrences(of: "e-0", with: "e-").replacingOccurrences(of: "e+0", with: "e+")
}

/// A non-negative number as decimal digits, the way Intl.NumberFormat sees
/// it: the shortest decimal that reads back as the same double (1.005 is
/// "1.005", not 1.00499…), so rounding it half away from zero gives Intl's
/// answer (1.005 → "1.01" with two decimals).
struct DecimalDigits {
  /// Significant digits, no leading zeros ("1005" for 1.005); empty for 0.
  var digits: [UInt8]
  /// The decimal point sits after this many digits (may be ≤ 0 or > count).
  var point: Int

  init(_ x: Double) {
    precondition(x.isFinite && x >= 0)
    // Swift's description is the shortest round-trip form ("1.005",
    // "1e-05", "1.2345678e+16").
    let s = "\(x)"
    var mantissa = Substring(s)
    var exponent = 0
    if let e = s.firstIndex(where: { $0 == "e" || $0 == "E" }) {
      mantissa = s[..<e]
      exponent = Int(s[s.index(after: e)...])!
    }
    let parts = mantissa.split(separator: ".", omittingEmptySubsequences: false)
    let whole = parts[0]
    let frac = parts.count > 1 ? parts[1] : ""
    var ds = (whole + frac).map { UInt8($0.asciiValue! - 48) }
    var point = whole.count + exponent
    while let first = ds.first, first == 0 {
      ds.removeFirst()
      point -= 1
    }
    while let last = ds.last, last == 0 { ds.removeLast() }
    digits = ds
    self.point = ds.isEmpty ? 1 : point
  }

  /// Rounded half away from zero to `decimals` places after the point:
  /// (integer digits, fraction digits padded to `decimals`).
  func fixed(_ decimals: Int) -> (whole: String, fraction: String) {
    let keep = point + decimals  // digits kept from `digits`
    var kept: [UInt8]
    if keep < 0 {
      kept = []
    } else {
      kept = Array(digits.prefix(keep))
      while kept.count < keep { kept.append(0) }
      if keep < digits.count, digits[keep] >= 5 { Self.increment(&kept) }
    }
    // kept represents the value × 10^decimals as an integer (maybe longer
    // after a carry); split it at `decimals` from the right.
    var text = kept.map { String($0) }.joined()
    if text.isEmpty { text = "0" }
    if text.count <= decimals { text = String(repeating: "0", count: decimals - text.count + 1) + text }
    let cut = text.index(text.endIndex, offsetBy: -decimals)
    var whole = String(text[..<cut])
    while whole.count > 1, whole.hasPrefix("0") { whole.removeFirst() }
    return (whole, String(text[cut...]))
  }

  /// Rounded half away from zero to `n` significant digits, as a plain
  /// decimal without trailing zeros ("0.0245", "1").
  func significant(_ n: Int) -> String {
    guard !digits.isEmpty else { return "0" }
    var kept = Array(digits.prefix(n))
    var point = self.point
    if n < digits.count, digits[n] >= 5 {
      let before = kept.count
      Self.increment(&kept)
      if kept.count > before { point += 1 }
    }
    while let last = kept.last, last == 0 { kept.removeLast() }
    let ds = kept.map { String($0) }.joined()
    if point <= 0 { return "0." + String(repeating: "0", count: -point) + ds }
    if point >= ds.count { return ds + String(repeating: "0", count: point - ds.count) }
    let i = ds.index(ds.startIndex, offsetBy: point)
    return "\(ds[..<i]).\(ds[i...])"
  }

  /// Adds one to the last digit, carrying (an empty array becomes [1]).
  private static func increment(_ ds: inout [UInt8]) {
    var i = ds.count - 1
    while i >= 0 {
      if ds[i] == 9 {
        ds[i] = 0
        i -= 1
      } else {
        ds[i] += 1
        return
      }
    }
    ds.insert(1, at: 0)
  }
}
