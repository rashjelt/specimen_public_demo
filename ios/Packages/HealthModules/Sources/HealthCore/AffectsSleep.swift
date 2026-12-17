// A supplement's Affects sleep settings on its edit card (late doses plan
// step 2, 2026-11-25): what the card starts with, the hours fields as typed,
// and the "Late:" line from the half-life.
import Foundation

public enum AffectsSleep {
  /// "Late within … h" starts here when the switch is turned on (the user's number).
  public static let defaultLateHours = 9.0  // science: decisions.md 2026-11-25

  /// How much of one dose is still in the body `hours` after taking it: the
  /// same halving as caffeine's, with the item's own half-life.
  public static func leftAfter(strength: Double, hours: Double, halfLife: Double) -> Double {
    CaffeineClearance.leftOf([CaffeineDose(mg: strength, hoursBefore: hours)], halfLifeH: halfLife)
  }

  /// The card's line under the hours: what one dose taken at the late limit
  /// leaves at sleep, so any amount at or above it is late.
  public static func lateLine(strength: Double, unit: String, hours: Double, halfLife: Double) -> String {
    let left = leftAfter(strength: strength, hours: hours, halfLife: halfLife)
    return "Late: \(Format.amount(left)) \(unit) or more still in your body when you fall asleep."
  }

  /// An hours field as typed: empty is nil; a number is checked by `check`
  /// (LoggedInput's messages), anything else asks for a number.
  public static func typedHours(_ text: String, check: (Double?) -> String?) -> (value: Double?, error: String?) {
    let t = text.trimmingCharacters(in: .whitespaces)
    if t.isEmpty { return (nil, nil) }
    guard let x = Format.parseDecimal(t) else { return (nil, "Type the hours as a number") }
    return (x, check(x))
  }
}
