// A saved number in a form's field (2026-12-08): the eye sees it rounded,
// Save keeps the stored value while the field still shows that text, and a
// number typed is saved as typed (the user's rule, 2026-11-10). Before
// this a field showed the stored value in full ("0.6452") so an unchanged
// save wouldn't round it (docs/audit-save-failures-plan.md step 3,
// docs/ingredient-read-back-plan.md). Tested in ReadBackTests.
import Foundation

extension Format {
  /// A saved number as a form's field shows it: `kg`'s 2 decimals with
  /// trailing zeros trimmed; one that would read 0 there (below 0.005)
  /// shows 2 significant digits. nil → "".
  public static func field(_ n: Double?) -> String {
    guard let n, n.isFinite else { return "" }
    let r = jsRound(n * 100) / 100
    if r == 0, n != 0 { return (n.sign == .minus ? "−" : "") + DecimalDigits(abs(n)).significant(2) }
    return fmt(r, min: 0, max: 2)
  }

  /// `field` with a decimal comma and no group spaces ("22,56", "1000,25"):
  /// a set's weight in its row and a label line.
  public static func fieldComma(_ n: Double) -> String {
    field(n).replacingOccurrences(of: group, with: "").replacingOccurrences(of: ".", with: ",")
  }
}

/// One field's saved number: the text it starts with, and the value Save
/// keeps while that text is left alone.
public struct ReadBack: Sendable, Hashable {
  public let stored: Double?
  /// What the field shows: rounded (`Format.field`).
  public let text: String
  /// The stored value in full, for a form whose checks read text.
  let full: String

  public init(_ stored: Double?, comma: Bool = false) {
    self.stored = stored.flatMap { $0.isFinite ? $0 : nil }
    text = self.stored.map { comma ? Format.fieldComma($0) : Format.field($0) } ?? ""
    full = comma ? self.stored.map(Format.asSavedComma) ?? "" : Format.asSaved(self.stored)
  }

  /// The field still shows what it started with. A form drops its ReadBack
  /// once the field shows anything else (`kept`), so clearing the field and
  /// typing the same text saves what was typed.
  public func unchanged(_ typed: String) -> Bool {
    stored != nil && typed.trimmingCharacters(in: .whitespacesAndNewlines) == text
  }

  /// The number to save: the stored one while unchanged, else as typed
  /// (nil when empty or not a number).
  public func value(_ typed: String) -> Double? { unchanged(typed) ? stored : Format.parseDecimal(typed) }

  /// The text to save, for a form that reads its fields as text: the
  /// stored value in full while unchanged, else as typed.
  public func saving(_ typed: String) -> String { unchanged(typed) ? full : typed }

  /// A form's ReadBacks after its fields changed (keyed as `texts`): each
  /// kept only while its field still shows its text. A field with no text
  /// in `texts` keeps its own.
  public static func kept(_ backs: [String: ReadBack], texts: [String: String]) -> [String: ReadBack] {
    backs.filter { k, b in texts[k].map(b.unchanged) ?? true }
  }
}

/// A label box's saved lines ("Omega-3 0,65 g"): each amount rounded as a
/// field is, and each line left as it was saved with its stored amount.
public struct LabelReadBack: Sendable, Equatable {
  public let text: String
  /// Shown line → the same line with its amount in full.
  private(set) var full: [String: String]

  public init(_ list: [Micro]) {
    let lines = list.map { m in
      (shown: "\(m.name) \(Format.fieldComma(m.amount)) \(m.unit)", full: "\(m.name) \(Format.asSavedComma(m.amount)) \(m.unit)")
    }
    text = lines.map(\.shown).joined(separator: "\n")
    full = Dictionary(lines.map { ($0.shown, $0.full) }, uniquingKeysWith: { a, _ in a })
  }

  /// The box's text to read on save: each line left as shown becomes its
  /// full line; every other line as typed.
  public func saving(_ typed: String) -> String {
    typed.components(separatedBy: "\n").map { line in
      full[line.trimmingCharacters(in: .whitespaces)] ?? line
    }.joined(separator: "\n")
  }

  /// After the box changed: only the lines it still shows keep their
  /// stored amount, so a line edited and typed back is read as typed.
  public func kept(in typed: String) -> LabelReadBack {
    let lines = Set(typed.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) })
    var out = self
    out.full = full.filter { lines.contains($0.key) }
    return out
  }
}

extension SetRow {
  /// The row's kg to save: the stored weight while the row shows it as
  /// loaded, else as typed; nil when empty or not a number.
  public var kg: Double? {
    if SessionSets.blank(weight) { return nil }
    return ReadBack(savedKg, comma: true).value(weight)
  }

  /// Puts a weight in the row: shown rounded, kept in full.
  public mutating func setKg(_ kg: Double) {
    savedKg = kg
    weight = SessionSets.rowWeightText(kg)
  }
}
