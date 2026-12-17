// The barcode audit's fixes (2026-11-16): a fetch's numbers kept to 4
// significant digits, a UPC-E code expanded to the UPC-A it stands for, the
// energy check under the Barcode row and the lines that say what a scan
// did. Pure, tested in OpenFoodFactsChecksTests.
import Foundation

extension OpenFoodFacts {
  // MARK: Open Food Facts' arithmetic

  /// A number as Open Food Facts stores it (its own division and float
  /// storage: 8.19999980926514, 242.857142857143) back to 4 significant
  /// digits, never changing the integer part: rounded to max(0, 4 − the
  /// integer's digits) decimals, half away from zero, in decimal. 8.2,
  /// 356.3, 242.9, 38.71, 0.6452; 2312 and 22.5 stay.
  public static func clean(_ x: Decimal) -> Decimal {
    var whole = Decimal()
    var a = x < 0 ? -x : x
    NSDecimalRound(&whole, &a, 0, .down)
    let digits = whole == 0 ? 0 : NSDecimalNumber(decimal: whole).stringValue.count
    var out = Decimal()
    var v = x
    NSDecimalRound(&out, &v, max(0, 4 - digits), .plain)
    return out
  }

  /// Grams (or kcal, kJ) as fetched into `unit`, times `factor` (salt g →
  /// sodium mg: 400), then cleaned: "8.2", "551". Nil for a negative or
  /// non-finite number.
  public static func cleaned(_ value: Double, to unit: String = "g", factor: Decimal = 1) -> String? {
    guard let s = fromGrams(value, to: unit), let d = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
    return NSDecimalNumber(decimal: clean(d * factor)).stringValue
  }

  // MARK: UPC-E

  /// An 8-digit UPC-E (the number system 0 or 1, six digits, the check
  /// digit) as the 13 digits the scanner gives its UPC-A: a leading 0 and
  /// the UPC-A from GS1's expansion. Nil when it isn't a UPC-E or the check
  /// digit doesn't match.
  public static func upcEToEAN13(_ code: String) -> String? {
    let d = code.compactMap(\.wholeNumberValue)
    guard code.count == 8, d.count == 8, d[0] == 0 || d[0] == 1 else { return nil }
    let x = Array(d[1...6])
    let body: [Int]
    switch x[5] {
    case 0...2: body = [x[0], x[1], x[5], 0, 0, 0, 0, x[2], x[3], x[4]]
    case 3: body = [x[0], x[1], x[2], 0, 0, 0, 0, 0, x[3], x[4]]
    case 4: body = [x[0], x[1], x[2], x[3], 0, 0, 0, 0, 0, x[4]]
    default: body = [x[0], x[1], x[2], x[3], x[4], 0, 0, 0, 0, x[5]]
    }
    let upcA = [d[0]] + body
    guard checkDigit(upcA) == d[7] else { return nil }
    return "0" + (upcA + [d[7]]).map(String.init).joined()
  }

  /// GS1's check digit for the digits before it: from the right, ×3, ×1, …
  public static func checkDigit(_ digits: [Int]) -> Int {
    var sum = 0
    for (i, n) in digits.reversed().enumerated() { sum += i % 2 == 0 ? n * 3 : n }
    return (10 - sum % 10) % 10
  }

  // MARK: The energy check

  /// One orange line when the form's kcal differs from what its fat, carbs,
  /// fibre and protein give (the EU's factors, Regulation (EU) No 1169/2011
  /// Annex XIV: 9, 4, 2 and 4 kcal per g, polyols 2.4 within the carbs) by
  /// `FoodTables.labelDiffers` (energy). Needs kcal, fat, carbs and
  /// protein; never when the product has alcohol. Only informs.
  public static func energyCheck(
    kcal: Double?, fat: Double?, carbs: Double?, protein: Double?, fibre: Double?, polyols: Double = 0, alcohol: Double = 0
  ) -> String? {
    guard let kcal, let fat, let carbs, let protein, alcohol <= 0 else { return nil }
    let p = min(max(polyols, 0), carbs)
    let e = Nutrition.energyFactors
    let parts = e.fat * fat + e.carbs * (carbs - p) + e.polyols * p + e.protein * protein + e.fibre * (fibre ?? 0)
    let d = abs(parts - kcal)
    let rule = FoodTables.labelDiffers
    guard d > rule.share * kcal, d > rule.kcal else { return nil }
    return "Energy doesn't add up: \(Format.metric(kcal)) kcal, the fat, carbs, fibre and protein give \(Format.metric(parts)) kcal. Check the pack."
  }

  // MARK: What a scan did

  /// "Missing: protein, carbs.": the form's required fields still empty
  /// after a fetch, in the order kcal, protein, carbs.
  public static func missing(_ empty: Set<MacroKey>) -> String? {
    let words = [(MacroKey.kcal, "kcal"), (.protein, "protein"), (.carbs, "carbs")].filter { empty.contains($0.0) }.map(\.1)
    return words.isEmpty ? nil : "Missing: \(words.joined(separator: ", "))."
  }
}
