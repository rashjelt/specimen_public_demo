// What one Open Food Facts fetch put in the ingredient form (the barcode
// audit, 2026-11-16), so a scan of another code, or × on the Barcode row,
// takes it back: every text, list value and paste-box line still exactly as
// the fetch left it goes back to what it was; anything typed or changed
// since stays. Worked out by comparing the form before and after the fetch
// was applied, so it follows whatever the fetch's rules filled. Tested in
// BarcodeFillTests.
import Foundation

public struct BarcodeFill: Sendable, Equatable {
  /// The form's values a fetch can fill: its texts by a key of the form's
  /// choosing (names, brand, unit, the fields, the "of which" fields), the
  /// micronutrient list, and the paste box's text.
  public struct Form: Sendable, Equatable {
    public var texts: [String: String]
    public var micros: [Micro]
    public var paste: String

    public init(texts: [String: String], micros: [Micro], paste: String) {
      self.texts = texts
      self.micros = micros
      self.paste = paste
    }
  }

  public struct Change: Sendable, Equatable {
    public var from: String
    public var to: String
  }

  public var texts: [String: Change]
  /// The list values the fetch put in, and those they took the place of.
  public var micros: [Micro]
  public var replaced: [Micro]
  /// The lines it offered to the paste box.
  public var offered: [String]

  public init(before: Form, after: Form) {
    var texts: [String: Change] = [:]
    for (k, to) in after.texts where (before.texts[k] ?? "") != to { texts[k] = Change(from: before.texts[k] ?? "", to: to) }
    self.texts = texts
    let was = Set(before.micros)
    let now = Set(after.micros)
    micros = after.micros.filter { !was.contains($0) }
    replaced = before.micros.filter { !now.contains($0) }
    let old = Set(Self.lines(before.paste))
    offered = Self.lines(after.paste).filter { !old.contains($0) }
  }

  public var isEmpty: Bool { texts.isEmpty && micros.isEmpty && replaced.isEmpty && offered.isEmpty }

  /// The form with this fetch taken back: a text still as the fetch set it
  /// goes back to what it was; a list value still as fetched goes, and the
  /// value it replaced comes back unless the nutrient has another value
  /// now; an offered line still in the box goes.
  public func takenBack(from form: Form) -> Form {
    var out = form
    for (k, c) in texts where (form.texts[k] ?? "") == c.to { out.texts[k] = c.from }
    let fetched = Set(micros)
    let kept = form.micros.filter { !fetched.contains($0) }
    let present = Set(kept.map(Micros.sameNutrient))
    let back = replaced.filter { !present.contains(Micros.sameNutrient($0)) }
    out.micros = back.isEmpty ? kept : Micros.merge(kept + back)
    if !offered.isEmpty { out.paste = FoodTables.reviewOffer(form.paste, previous: Set(offered), lines: []).text }
    return out
  }

  static func lines(_ text: String) -> [String] {
    text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }
}
