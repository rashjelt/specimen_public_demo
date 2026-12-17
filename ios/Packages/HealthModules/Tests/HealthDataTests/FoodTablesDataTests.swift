// The bundled food tables file (Food plan step 2a), read as the app reads
// it: the generated ios/HealthApp/FoodTables.sqlite. A column read wrong
// would fill wrong values with nothing on screen to show it.
import Foundation
import HealthCore
import Testing

@testable import HealthData

@Suite struct FoodTablesDataTests {
  static let file: FoodTablesFile = {
    let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return try! FoodTablesFile(path: repo.appendingPathComponent("HealthApp/FoodTables.sqlite").path)
  }()

  @Test func readsAFoodAsPublished() throws {
    let f = try #require(try Self.file.food(.fineli, code: "11005"))
    #expect(f.nameFi == "NELJÄN VILJAN HIUTALE")
    #expect(f.values["Iodine µg"] == 20)
    #expect(f.values["Energy kcal"] == 336)
    let m = try #require(try Self.file.food(.matvaretabellen, code: "05.034"))
    #expect(m.values["Iodine µg"] == 0.7)
    // An empty cell (not analysed) is absent, never zero.
    let u = try #require(try Self.file.food(.usda, code: "167512"))
    #expect(u.values["Histidine g"] == nil)
    #expect(u.values["Protein g"] == 5.88)
    #expect(u.category == "Baked Products")
  }

  /// Step 3: the Open Food Facts list as the app reads it, each kind in its
  /// own map; an ingredient and a category with one id never mix.
  @Test func readsTheOpenFoodFactsList() throws {
    let links = try Self.file.openFoodFactsLinks()
    #expect(links.ingredients["en:sugar"] == .food(.fineli, "1"))
    #expect(links.ingredients["en:mango"] == .food(.matvaretabellen, "06.542"))
    #expect(links.ingredients["en:water"] == .skip)
    #expect(links.ingredients["en:ferment"] == .ferment)
    #expect(links.categories["en:rolled-oats"] == .food(.fineli, "153"))
    #expect(links.categories["en:broccoli"] == .food(.fineli, "324"))
    #expect(links.ingredients["en:rolled-oats"] == nil)
    // Every food it names opens, and a Matvaretabellen row solves in a mix.
    for case .food(let t, let code) in Array(links.ingredients.values) + Array(links.categories.values) {
      #expect(try Self.file.food(t, code: code) != nil)
    }
    let flour = try #require(try Self.file.food(.fineli, code: "110"))
    let mango = try #require(try Self.file.food(.matvaretabellen, code: "06.542"))
    let w = FoodMix.solve([flour, mango], label: [.kcal: 300, .carbs: 60], fixed: [0: 70])
    #expect(w[0] == 70 && w[1] > 0)
  }

  @Test func searchesByFinnishOrEnglishName() throws {
    let fi = try Self.file.search(.fineli, query: "neljän viljan", form: [:])
    #expect(fi.first?.code == "11005")
    let en = try Self.file.search(.fineli, query: "4 grain flakes", form: [:])
    #expect(en.contains { $0.code == "11005" })
    // Without the dots: "paaryna" finds päärynä.
    #expect(try Self.file.search(.fineli, query: "paaryna", form: [:]).contains { $0.nameFi?.hasPrefix("PÄÄRYNÄ") == true })
    let usda = try Self.file.search(.usda, query: "wheat flour white", form: [:])
    #expect(!usda.isEmpty)
    #expect(!usda.contains { FoodTables.hidden($0) })
  }

  /// 2026-11-15: the three tables in one ranked list. A table left out or
  /// ranked apart would only show as missing or worse results.
  @Test func searchesSeveralTablesTogether() throws {
    let all: [FoodTable] = [.fineli, .matvaretabellen, .usda]
    let oats = try Self.file.search(all, query: "oats", form: [:])
    #expect(Set(oats.map(\.table)) == Set(all))
    #expect(oats.count <= 50)
    #expect(!oats.contains { FoodTables.hidden($0) })
    // The one-table search is the same search over one table.
    #expect(try Self.file.search(.usda, query: "oats", form: [:]) == Self.file.search([.usda], query: "oats", form: [:]))
    // With the form's values, a food that fits leads, whichever its table.
    let form: [MacroKey: Double] = [.kcal: 380, .fat: 7, .carbs: 66, .protein: 13]
    let ranked = try Self.file.search(all, query: "oats", form: form)
    let first = try #require(ranked.first)
    #expect(FoodTables.fits(first, form: form))
  }

  /// Step 2b: a profile read with its Fineli food, its linked foods and its
  /// prefer line (a JSON or join read wrong would fill from the wrong food).
  @Test func readsProfilesWithTheirLinks() throws {
    let all = try Self.file.profiles()
    let p = try #require(all.first { $0.id == "four-grain-flakes" })
    #expect(p.food.code == "11005")
    #expect(p.links[.matvaretabellen] == "05.034")
    #expect(p.links[.usda] == nil)
    #expect(p.prefer["Iodine µg"] == .matvaretabellen)
    #expect(try Self.file.links(fineli: "11005") == p.links)
    // A pair kept with its reason is not linked.
    #expect(try Self.file.links(fineli: "33")[.matvaretabellen] == nil)
    #expect(Set(all.map(\.food.code)).count == all.count)
    // An estimate read from the file's JSON becomes a catalogue nutrient.
    let egg = try #require(all.first { $0.id == "egg" })
    #expect(FoodTables.estimates(egg).map(\.key) == ["biotin"])
    #expect(FoodTables.estimates(egg).first?.source == "estimate:egg")
  }

  /// The search runs on each keystroke: a one-letter query matches most of
  /// USDA. Printed so a slow file shows up in the log. The search's own CPU
  /// time (ThreadCPU.swift), after one search that warms SQLite's cache; the
  /// best of three, since a run on an efficiency core costs more CPU time.
  @Test func searchIsQuick() throws {
    let all: [FoodTable] = [.fineli, .matvaretabellen, .usda]
    let form: [MacroKey: Double] = [.kcal: 360, .fat: 7, .carbs: 58, .protein: 13]
    _ = try Self.file.search(all, query: "a", form: form)
    for (t, q) in [([FoodTable.usda], "a"), ([.fineli], "kaurahiutale"), ([.usda], "oat flakes"), (all, "a"), (all, "oat flakes")] {
      let runs = try (0..<3).map { _ in try timed { try Self.file.search(t, query: q, form: form) } }
      let best = runs.map(\.cpuMs).min()!
      print("food tables search \(t.map(\.rawValue).joined(separator: "+")) \"\(q)\": \(Int(best)) ms CPU, \(Int(runs.map(\.wallMs).min()!)) ms wall")
      #expect(best < 1000)
    }
  }
}
