// A product from Open Food Facts (Food plan step 3, barcode, 2026-11-13):
// the answer read, its values per 100 g turned into label lines for the
// label reader (`Micros.parseLabelText`, the paste box's), and its
// ingredient list matched to table foods by the curated list
// (data/food-tables/openfoodfacts.csv, checked by scripts/food-tables.mts).
// Pure, tested in OpenFoodFactsTests; HealthData fetches, the form applies.
import Foundation

/// One product as fetched: only the fields the request asks for.
public struct OFFProduct: Sendable, Equatable {
  public var name: String?
  public var nameFi: String?
  /// `product_name_en` and the first of `brands` (2026-11-16).
  public var nameEn: String?
  public var brand: String?
  /// Per 100 g ("fat_100g"); vitamins and minerals in grams.
  public var nutriments: [String: Double]
  public var ingredients: [OFFIngredient]
  public var ingredientsTextFi: String?
  public var categories: [String]
  /// The barcode audit (2026-11-16): whether its values are per 100 ml
  /// (`nutrition_data_per`).
  public var perMl: Bool

  public init(
    name: String? = nil, nameFi: String? = nil, nutriments: [String: Double] = [:], ingredients: [OFFIngredient] = [],
    ingredientsTextFi: String? = nil, categories: [String] = [], nameEn: String? = nil, brand: String? = nil,
    perMl: Bool = false
  ) {
    self.perMl = perMl
    self.name = name
    self.nameFi = nameFi
    self.nameEn = nameEn
    self.brand = brand
    self.nutriments = nutriments
    self.ingredients = ingredients
    self.ingredientsTextFi = ingredientsTextFi
    self.categories = categories
  }

  /// The Name field's (English only, 2026-11-16): `product_name_en`, else
  /// the product's own `product_name` as it comes, in whatever language
  /// (the user can edit it), else `product_name_fi`.
  public var title: String? { FoodNames.saved(nameEn) ?? FoodNames.saved(name) ?? FoodNames.saved(nameFi) }
}

/// A top-level ingredient: its taxonomy id ("en:sugar"), the label's text,
/// and the printed percentage where the label has one.
public struct OFFIngredient: Sendable, Equatable {
  public var id: String
  public var text: String?
  public var percent: Double?

  public init(id: String, text: String? = nil, percent: Double? = nil) {
    self.id = id
    self.text = text
    self.percent = percent
  }
}

/// What the curated list says of an id.
public enum OFFLink: Sendable, Equatable, Hashable {
  case food(FoodTable, String)
  /// Not a food (water, flavouring, an additive class): left out silently.
  case skip
  /// A culture or ferment: left out of a mix, but the product isn't a single food.
  case ferment
}

/// The curated list, as the bundled tables carry it.
public struct OFFLinks: Sendable, Equatable {
  public var ingredients: [String: OFFLink]
  public var categories: [String: OFFLink]

  public init(ingredients: [String: OFFLink] = [:], categories: [String: OFFLink] = [:]) {
    self.ingredients = ingredients
    self.categories = categories
  }
}

/// A product's ingredient list against the tables: the mix's rows in label
/// order, the food ingredients without a match, and the one food a
/// single-food product suggests.
public struct OFFMatch: Sendable, Equatable {
  public var recipe: [RecipeItem] = []
  public var unmatched: [String] = []
  public var suggested: RecipeItem?

  public init(recipe: [RecipeItem] = [], unmatched: [String] = [], suggested: RecipeItem? = nil) {
    self.recipe = recipe
    self.unmatched = unmatched
    self.suggested = suggested
  }
}

/// A label line and the value it stands for.
public struct OFFLine: Sendable, Equatable {
  public enum Value: Sendable, Equatable {
    case macro(MacroKey, Double)
    case micro(Micro)
  }

  /// "Fat 6.5 g, Open Food Facts": as the paste box shows it.
  public let line: String
  public let value: Value
}

public enum OpenFoodFacts {
  /// Saved with each value from a fetch.
  public static let source = "openfoodfacts"
  public static let label = "Open Food Facts"
  /// `foods.catalog_source` of a food made from a fetch.
  public static let catalogSource = "openfoodfacts"

  public static let fields = [
    "product_name", "product_name_fi", "product_name_en", "brands", "nutriments", "ingredients", "ingredients_text_fi", "categories_tags",
    "nutrition_data_per",
  ]

  public static func url(_ code: String) -> URL? {
    guard isBarcode(code) else { return nil }
    return URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code)?fields=\(fields.joined(separator: ","))")
  }

  /// EAN-13, EAN-8, UPC: digits as scanned, 8 to 14 (`foods.barcode`).
  public static func isBarcode(_ code: String) -> Bool {
    (8...14).contains(code.count) && code.allSatisfy { $0.isASCII && $0.isNumber }
  }

  /// "Specimen/0.1 (alias@example.org)", or without a contact in the build
  /// (Secrets.xcconfig), "Specimen/0.1 (personal app, one user)".
  public static func userAgent(version: String, contact: String?) -> String {
    let c = contact?.trimmingCharacters(in: .whitespaces) ?? ""
    return "Specimen/\(version) (\(c.isEmpty || c.hasPrefix("$(") ? "personal app, one user" : c))"
  }

  public struct BadAnswer: Error, Equatable {}

  /// The answer: a product (HTTP 200, status 1), nil when Open Food Facts
  /// doesn't have it (404, or status 0); anything else is an error.
  public static func read(status: Int, data: Data) throws -> OFFProduct? {
    guard status == 200 || status == 404 else { throw BadAnswer() }
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      if status == 404 { return nil }
      throw BadAnswer()
    }
    guard status == 200, (root["status"] as? NSNumber)?.intValue == 1, let p = root["product"] as? [String: Any] else { return nil }
    var n: [String: Double] = [:]
    for (k, v) in p["nutriments"] as? [String: Any] ?? [:] {
      guard k.hasSuffix("_100g"), let x = (v as? NSNumber)?.doubleValue, x.isFinite else { continue }
      n[String(k.dropLast(5))] = x
    }
    let ingredients = (p["ingredients"] as? [[String: Any]] ?? []).compactMap { i -> OFFIngredient? in
      guard let id = i["id"] as? String, !id.isEmpty else { return nil }
      return OFFIngredient(id: id, text: i["text"] as? String, percent: (i["percent"] as? NSNumber)?.doubleValue)
    }
    return OFFProduct(
      name: p["product_name"] as? String, nameFi: p["product_name_fi"] as? String, nutriments: n, ingredients: ingredients,
      ingredientsTextFi: p["ingredients_text_fi"] as? String, categories: p["categories_tags"] as? [String] ?? [],
      nameEn: p["product_name_en"] as? String, brand: firstBrand(p["brands"] as? String),
      perMl: (p["nutrition_data_per"] as? String)?.lowercased() == "100ml")
  }

  /// "Valio, Arla" → "Valio": the first of the comma list.
  public static func firstBrand(_ brands: String?) -> String? {
    FoodNames.saved(brands?.split(separator: ",").first.map(String.init))
  }

  // MARK: Values

  /// The form's label values, in the label's order: kcal (else kJ), fat,
  /// the "of which" fats, carbs, sugars, fibre, protein; salt follows as
  /// sodium.
  static let labelOrder: [(key: String, name: String)] = [
    ("fat", "Fat"), ("saturated-fat", "Saturated fat"), ("monounsaturated-fat", "Monounsaturated fat"),
    ("polyunsaturated-fat", "Polyunsaturated fat"), ("carbohydrates", "Carbohydrates"), ("sugars", "Sugars"),
    ("fiber", "Fibre"), ("proteins", "Protein"),
  ]

  /// The rest Open Food Facts gives, by the app's nutrient (folates only
  /// where vitamin-b9 is missing); sodium comes from salt.
  static let others: [(key: String, def: String)] = [
    ("trans-fat", "trans_fat"), ("starch", "starch"), ("vitamin-a", "vitamin_a"), ("vitamin-d", "vitamin_d"),
    ("vitamin-e", "vitamin_e"), ("vitamin-k", "vitamin_k"), ("vitamin-c", "vitamin_c"), ("vitamin-b1", "thiamin"),
    ("vitamin-b2", "riboflavin"), ("vitamin-pp", "niacin"), ("pantothenic-acid", "pantothenic_acid"),
    ("vitamin-b6", "vitamin_b6"), ("biotin", "biotin"), ("vitamin-b9", "folate"), ("folates", "folate"),
    ("vitamin-b12", "vitamin_b12"), ("potassium", "potassium"), ("chloride", "chloride"), ("calcium", "calcium"),
    ("phosphorus", "phosphorus"), ("magnesium", "magnesium"), ("iron", "iron"), ("zinc", "zinc"), ("copper", "copper"),
    ("manganese", "manganese"), ("fluoride", "fluoride"), ("selenium", "selenium"), ("chromium", "chromium"),
    ("molybdenum", "molybdenum"), ("iodine", "iodine"), ("omega-3-fat", "omega3"), ("cholesterol", "cholesterol"),
    ("caffeine", "caffeine"),
  ]

  /// Grams as a number in `unit` (g, mg, µg), worked out in decimal, so
  /// 0.00002 g is "20" µg and not 19.999999999999996.
  public static func fromGrams(_ grams: Double, to unit: String) -> String? {
    guard grams.isFinite, grams >= 0,
      let d = Decimal(string: "\(grams)", locale: Locale(identifier: "en_US_POSIX"))
    else { return nil }
    let factor: Decimal = unit == "µg" ? 1_000_000 : unit == "mg" ? 1000 : 1
    return NSDecimalNumber(decimal: d * factor).stringValue
  }

  /// One line read by the label reader: what it fills, with the source.
  static func read(_ raw: String) -> OFFLine? {
    let r = Micros.parseLabelText(raw)
    let line = "\(raw), \(label)"
    if let (k, v) = r.macros.first { return OFFLine(line: line, value: .macro(k, v)) }
    guard r.micros.count == 1, var m = r.micros.first else { return nil }
    m.source = source
    return OFFLine(line: line, value: .micro(m))
  }

  /// The label values (kcal and the form's fields, salt as sodium), each
  /// kept to 4 significant digits (`clean`). Sodium is worked out from the
  /// salt as fetched and then cleaned, and shown as a sodium line, so the
  /// line and the value it stands for are the same number.
  public static func labelValues(_ p: OFFProduct) -> [OFFLine] {
    let n = p.nutriments
    var raw: [String] = []
    if let kcal = n["energy-kcal"], let s = cleaned(kcal) {
      raw.append("Energy \(s) kcal")
    } else if let kj = n["energy-kj"] ?? n["energy"], let s = cleaned(kj) {
      raw.append("Energy \(s) kJ")
    }
    for (key, name) in labelOrder {
      if let v = n[key], let s = cleaned(v) { raw.append("\(name) \(s) g") }
    }
    if let salt = n["salt"], let s = cleaned(salt, factor: 400) { raw.append("Sodium \(s) mg") }
    return raw.compactMap(read)
  }

  /// The vitamins, minerals and other nutrients. A zero is left out (Open
  /// Food Facts saves a blank field as 0).
  public static func otherValues(_ p: OFFProduct) -> [OFFLine] {
    var done: Set<String> = []
    var raw: [String] = []
    for (key, defKey) in others {
      guard !done.contains(defKey), let v = p.nutriments[key], v > 0,
        let def = Micros.defs.first(where: { $0.key == defKey }), let s = cleaned(v, to: def.unit), s != "0"
      else { continue }
      done.insert(defKey)
      raw.append("\(def.name) \(s) \(def.unit)")
    }
    return raw.compactMap(read)
  }

  // MARK: Ingredients

  static let additive = try! NSRegularExpression(pattern: "^en:e[0-9]")

  /// The product's ingredient list against the curated list. Only the top
  /// level is read: a compound ingredient ("dark chocolate") is one food.
  /// Additives, vitamins and the list's skips go silently; an id in another
  /// language with more than four words is a sentence, not an ingredient.
  /// Salt is Fineli's iodised salt only when the list says "jodioitu suola".
  /// A printed percentage is the row's typed grams per 100 g.
  public static func match(_ p: OFFProduct, links: OFFLinks) -> OFFMatch {
    var out = OFFMatch()
    var foodCount = 0
    var ferment = false
    var rowOf: [String: Int] = [:]
    var named: Set<String> = []
    let iodised = FoodTables.fold(p.ingredientsTextFi ?? "").contains("jodioitu suola")
    for i in p.ingredients {
      var id = i.id
      if ["en:salt", "en:sea-salt", "en:iodised-salt"].contains(id) {
        id = iodised || FoodTables.fold(i.text ?? "").contains("jodioitu") ? "en:iodised-salt" : "en:salt"
      }
      if additive.firstMatch(in: id, range: NSRange(id.startIndex..., in: id)) != nil || id.hasPrefix("en:vitamin") { continue }
      let text = i.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      switch links.ingredients[id] {
      case .skip: continue
      case .ferment:
        ferment = true
        foodCount += 1
      case .food(let table, let code):
        foodCount += 1
        let typed = i.percent.flatMap { (0...100).contains($0) ? $0 : nil }
        let key = "\(table.rawValue):\(code)"
        if let k = rowOf[key] {
          // The same food twice: one row, the grams summed when both are printed.
          let row = out.recipe[k]
          out.recipe[k] = RecipeItem(
            table: table, code: code, grams: row.typed && typed != nil ? row.grams + typed! : 0, typed: row.typed && typed != nil)
        } else {
          rowOf[key] = out.recipe.count
          out.recipe.append(RecipeItem(table: table, code: code, grams: typed ?? 0, typed: typed != nil))
        }
      case nil:
        let english = id.hasPrefix("en:")
        if !english, text.split(separator: " ").count > 4 { continue }
        foodCount += 1
        let name = english ? id.dropFirst(3).replacingOccurrences(of: "-", with: " ") : text.lowercased()
        if !name.isEmpty, named.insert(name).inserted { out.unmatched.append(name) }
      }
    }
    // The category first (the most specific mapped tag: the list goes from
    // broad to narrow), else the only ingredient.
    if let link = p.categories.reversed().lazy.compactMap({ links.categories[$0] }).first, case .food(let t, let c) = link {
      out.suggested = RecipeItem(table: t, code: c, grams: 0)
    } else if foodCount == 1, !ferment, out.recipe.count == 1 {
      out.suggested = RecipeItem(table: out.recipe[0].table, code: out.recipe[0].code, grams: 0)
    }
    return out
  }
}

// MARK: Into the form

extension OpenFoodFacts {
  /// Where a fetch's lines go. The label values fill only empty fields
  /// (kcal, fat, carbs, fibre, protein, the "of which" fields, sodium from
  /// salt when the list has none). The other nutrients replace a table's
  /// value but never one of the list's own (typed, pasted, read off the
  /// label or fetched before). All of them go straight in, or with `review`
  /// (Settings → Food, "Review barcode values before adding") to the paste
  /// box (2026-11-15: until then the other nutrients always went there).
  public static func place(
    _ p: OFFProduct, empty: Set<MacroKey>, emptyOfWhich: Set<String>, current: [Micro], review: Bool
  ) -> (direct: [OFFLine], toReview: [OFFLine]) {
    let has = Set(current.map(Micros.sameNutrient))
    let own = Set(current.filter { !FoodTables.isFilled($0.source) }.map(Micros.sameNutrient))
    let label = labelValues(p).filter { l in
      switch l.value {
      case .macro(let k, _): return empty.contains(k)
      case .micro(let m): return Micros.isOfWhich(m.key) ? emptyOfWhich.contains(m.key) : !has.contains(Micros.sameNutrient(m))
      }
    }
    let other = otherValues(p).filter { l in
      guard case .micro(let m) = l.value else { return false }
      return !own.contains(Micros.sameNutrient(m))
    }
    return review ? ([], label + other) : (label + other, [])
  }

  /// Lines by kind: the kcal and macro values, the nutrients (the "of
  /// which" ones and sodium among them), and for the paste box each
  /// nutrient line with its value and the macro lines.
  public static func split(_ lines: [OFFLine]) -> (
    macros: [MacroKey: Double], micros: [Micro], offered: [String: Micro], macroLines: Set<String>
  ) {
    var out: (macros: [MacroKey: Double], micros: [Micro], offered: [String: Micro], macroLines: Set<String>) = ([:], [], [:], [])
    for l in lines {
      switch l.value {
      case .macro(let k, let v):
        out.macros[k] = v
        out.macroLines.insert(l.line)
      case .micro(let m):
        out.micros.append(m)
        out.offered[l.line] = m
      }
    }
    return out
  }
}
