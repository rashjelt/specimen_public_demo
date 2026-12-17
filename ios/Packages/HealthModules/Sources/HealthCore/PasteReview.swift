// The paste box's offers and "Add pasted lines" (Food plan steps 2b and
// 3): what a fill or a fetch puts in the box, and what adding the box's
// lines does to the form. Tested in PasteReviewTests.
import Foundation

/// The box's lines read: the kcal and macros for the fields, the "of which"
/// values for theirs, the list after, and the lines left to fix.
public struct PastedLines: Sendable, Equatable {
  public var macros: [MacroKey: Double]
  public var ofWhich: [Micro]
  public var micros: [Micro]
  /// Every value read (kept and typed), for the "Read:" line.
  public var read: [Micro]
  public var skipped: [String]
  public var twice: [String]
}

extension FoodTables {
  /// The box after an offer: the new lines take the place of the previous
  /// offer's lines left as they were; the user's own lines stay.
  public static func reviewOffer(_ paste: String, previous: Set<String>, lines: [String]) -> (text: String, added: [String]) {
    let present = paste.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    return ((present.filter { !previous.contains($0) } + lines).joined(separator: "\n"), lines)
  }

  /// "Add pasted lines": an offered line left as it was keeps its value
  /// and source; the rest is read as a label (the source taken off first)
  /// and is "entered". The read values take the place of the list's for
  /// the same nutrients, as a paste always has.
  public static func addPasted(_ paste: String, offered: [String: Micro], current: [Micro]) -> PastedLines {
    let (kept, text) = readReviewed(paste, offered: offered)
    let r = Micros.parseLabelText(text)
    let typed = r.micros.filter { !Micros.isOfWhich($0.key) }.map { m -> Micro in
      var m = m
      m.source = entered
      return m
    }
    let typedKeys = Set(typed.map(Micros.sameNutrient))
    let rest = kept.filter { !Micros.isOfWhich($0.key) && !typedKeys.contains(Micros.sameNutrient($0)) } + typed
    let keys = Set(rest.map(Micros.sameNutrient))
    return PastedLines(
      macros: r.macros,
      ofWhich: kept.filter { Micros.isOfWhich($0.key) } + r.micros.filter { Micros.isOfWhich($0.key) },
      micros: Micros.merge(current.filter { !keys.contains(Micros.sameNutrient($0)) } + rest), read: kept + r.micros,
      skipped: r.skipped, twice: r.twice)
  }

  /// Caffeine with calories' "Add pasted lines" (per 100 ml): the kcal,
  /// carbs, sugar and caffeine fields as pasted (keyed "kcal", "carbs",
  /// "sugars", "caffeine"; shown rounded, saved as pasted), protein and fat
  /// (no field of their own), the other nutrients, and what was read for
  /// the "Read:" line.
  public static func caffeineFoodPaste(_ paste: String) -> CaffeineFoodPaste {
    let r = Micros.parseLabelText(paste)
    var out = CaffeineFoodPaste(fields: [:], protein: r.macros[.protein], fat: r.macros[.fat], others: [], read: [], label: r)
    if let k = r.macros[.kcal] { out.fields["kcal"] = ReadBack(k); out.read.append("kcal") }
    if out.protein != nil { out.read.append("protein") }
    if let c = r.macros[.carbs] { out.fields["carbs"] = ReadBack(c); out.read.append("carbs") }
    if out.fat != nil { out.read.append("fat") }
    if let s = Micros.amount(r.micros, "sugars") { out.fields["sugars"] = ReadBack(s); out.read.append("sugar") }
    if let c = Micros.amount(r.micros, "caffeine") { out.fields["caffeine"] = ReadBack(c); out.read.append("caffeine") }
    out.others = r.micros.filter { $0.key != "sugars" && $0.key != "caffeine" }
    out.read += out.others.map { $0.name.lowercased() }
    return out
  }

  /// A supplement with calories' pasted lines: each line that is only an
  /// energy, fat, protein or carbs value goes to its field (a later line
  /// for the same field wins; shown rounded, saved as pasted); `taken`
  /// counts them, `rest` is every other line, which stays in the box.
  public static func macroLines(_ text: String) -> (fields: [MacroKey: ReadBack], taken: Int, rest: [String]) {
    var fields: [MacroKey: ReadBack] = [:]
    var taken = 0
    var rest: [String] = []
    for line in text.components(separatedBy: "\n") {
      let m = Micros.parseLabelText(line).macros
      if m.count == 1, let (key, x) = m.first, [MacroKey.kcal, .fat, .protein, .carbs].contains(key) {
        fields[key] = ReadBack(x)
        taken += 1
      } else {
        rest.append(line)
      }
    }
    return (fields, taken, rest)
  }
}

/// What caffeine with calories' paste box read (`FoodTables.caffeineFoodPaste`).
public struct CaffeineFoodPaste: Sendable {
  public var fields: [String: ReadBack]
  public var protein: Double?
  public var fat: Double?
  public var others: [Micro]
  public var read: [String]
  /// The label as read: its lines left to fix.
  public var label: ParsedLabel
}
