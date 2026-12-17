/// Ingredient names (English only, 2026-11-16): a food has one name
/// (`foods.name`) and a brand. Rows show the brand on a line of its own;
/// one-line places show "Name (Brand)". Compared for duplicates (no two
/// ingredients with one name and brand, 2026-11-11): letters as typed, case
/// and extra spaces ignored.
public struct FoodName: Sendable, Equatable, Hashable {
  public var name: String
  public var brand: String?

  public init(_ name: String, brand: String? = nil) {
    self.name = name
    self.brand = brand
  }

  /// The name, trimmed ("" for none).
  public var plain: String { FoodNames.clean(name) }

  /// The brand, trimmed; nil when none.
  public var shownBrand: String? { FoodNames.saved(brand) }

  /// "Fat-free yoghurt (Valio)": the name, then the brand in parentheses.
  public var title: String {
    let name = plain
    guard let brand = shownBrand else { return name }
    return name.isEmpty ? brand : "\(name) (\(brand))"
  }

  /// A search finds the name and the brand.
  public func matches(_ needle: String) -> Bool {
    let n = FoodNames.key(needle)
    if n.isEmpty { return true }
    return [name, brand ?? ""].contains { FoodNames.key($0).contains(n) }
  }
}

public enum FoodNames {
  public static func key(_ name: String) -> String {
    name.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
  }

  /// Trimmed, "" for none.
  static func clean(_ s: String?) -> String { s?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

  /// A name field as saved: trimmed, nil when empty.
  public static func saved(_ s: String?) -> String? {
    let t = clean(s)
    return t.isEmpty ? nil : t
  }

  /// The id of the first of `names` that `name` repeats, skipping `except`:
  /// the same name and the same brand (none counts as one).
  public static func duplicate(of name: FoodName, in names: [(id: String, name: FoodName)], except: String? = nil) -> String? {
    let n = key(name.name)
    if n.isEmpty { return nil }
    let brand = key(name.brand ?? "")
    return names.first { other in
      other.id != except && key(other.name.name) == n && key(other.name.brand ?? "") == brand
    }?.id
  }
}
