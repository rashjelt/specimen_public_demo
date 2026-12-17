// Food profiles, links, estimates and the review switch (Food plan step
// 2b). A slip here fills a wrong value, or keeps a stale one, with nothing
// on screen to show it.
import Foundation
import Testing

@testable import HealthCore

@Suite struct FoodProfilesTests {
  static func food(_ t: FoodTable, _ code: String, _ values: [String: Double]) -> TableFood {
    TableFood(table: t, code: code, nameEn: "Food \(code)", values: values)
  }

  static let fineli = food(.fineli, "11005", ["Iodine µg": 20, "Iron mg": 3.5, "Energy kcal": 336, "Total Fat g": 3.36])
  static let matva = food(.matvaretabellen, "05.034", ["Iodine µg": 0.7, "Iron mg": 3.9, "Vitamin B12 µg": 0.1])
  static let profile = FoodProfile(
    id: "four-grain-flakes", nameFi: "Neljän viljan hiutale", nameEn: "4-grain flakes", search: "neljan viljan hiutale 4 grain flakes",
    food: fineli, links: [.matvaretabellen: "05.034"], prefer: ["Iodine µg": .matvaretabellen],
    estimates: [ProfileEstimate(nutrient: "Biotin", amount: 20, unit: "µg")])

  static func value(_ list: [Micro], _ key: String) -> Micro? { list.first { $0.key == key } }

  @Test func preferredTableFirstOnlyForTheLinkedFood() throws {
    let picks: [FoodTable: TableFood] = [.fineli: Self.fineli, .matvaretabellen: Self.matva]
    let out = FoodTables.fill([], picks: picks, profile: Self.profile)
    #expect(Self.value(out, "iodine")?.amount == 0.7)
    #expect(Self.value(out, "iodine")?.source == "matvaretabellen:05.034")
    // Everything else as without a profile: Fineli first.
    #expect(Self.value(out, "iron")?.source == "fineli:11005")
    // Another Matvaretabellen food than the linked one: Fineli's iodine.
    let other = Self.food(.matvaretabellen, "05.999", ["Iodine µg": 0.7])
    let changed = FoodTables.fill([], picks: [.fineli: Self.fineli, .matvaretabellen: other], profile: Self.profile)
    #expect(Self.value(changed, "iodine")?.source == "fineli:11005")
  }

  @Test func estimatesLastAndOnlyWithTheProfilesFood() throws {
    let out = FoodTables.fill([], picks: [.fineli: Self.fineli], profile: Self.profile)
    let biotin = try #require(Self.value(out, "biotin"))
    #expect(biotin.amount == 20)
    #expect(biotin.source == "estimate:four-grain-flakes")
    #expect(FoodTables.sourceLabel(biotin.source) == "estimate")
    #expect(FoodTables.profileId(out) == "four-grain-flakes")
    // Typed in the form: kept, the estimate not added.
    var typed = try #require(Micros.make("Biotin", 5, "µg"))
    typed.source = FoodTables.entered
    let withTyped = FoodTables.fill([typed], picks: [.fineli: Self.fineli], profile: Self.profile)
    #expect(withTyped.filter { $0.key == "biotin" } == [typed])
    // Another Fineli food: the profile's estimates and preference go.
    let oats = Self.food(.fineli, "1", ["Iron mg": 4])
    let switched = FoodTables.fill(out, picks: [.fineli: oats], profile: Self.profile)
    #expect(Self.value(switched, "biotin") == nil)
    #expect(Self.value(switched, "iron")?.source == "fineli:1")
    // An estimate is a filled value: a fill without the profile drops it.
    #expect(Self.value(FoodTables.fill(out, picks: [.fineli: Self.fineli]), "biotin") == nil)
  }

  @Test func linkedPicksFollowTheFineliFood() {
    // The new food's links replace both.
    var r = FoodTables.gapPicks(
      [.matvaretabellen: "a", .usda: "b"], auto: [], links: [.matvaretabellen: "m", .usda: "u"])
    #expect(r.picks == [.matvaretabellen: "m", .usda: "u"])
    #expect(r.auto == [.matvaretabellen, .usda])
    // A food without links: what the last link brought goes, a hand pick stays.
    r = FoodTables.gapPicks([.matvaretabellen: "m", .usda: "hand"], auto: [.matvaretabellen], links: [:])
    #expect(r.picks == [.usda: "hand"])
    #expect(r.auto.isEmpty)
  }

  @Test func onlyEmptyMacroFieldsFilled() {
    let f = Self.food(.fineli, "1", ["Energy kcal": 336, "Total Fat g": 3.36, "Protein g": 11.08, "Dietary Fiber g": 9.4])
    #expect(FoodTables.macroFill(f, empty: [.fat, .fiber, .carbs]) == [.fat: 3.36, .fiber: 9.4])
    #expect(FoodTables.plain(58.785) == "58.785")
    #expect(FoodTables.plain(336) == "336")
    #expect(FoodTables.plain(0.00001) == "0.00001")
  }

  @Test func reviewLinesKeepTheirSourceUnlessEdited() throws {
    let filled = FoodTables.fill([], picks: [.fineli: Self.fineli])
    let offered = FoodTables.offered(filled, current: [])
    #expect(Set(offered.map(\.line)) == ["Iron 3.5 mg, Fineli", "Iodine 20 µg, Fineli"])
    // Already in the list as it is: not offered again.
    #expect(FoodTables.offered(filled, current: filled).isEmpty)
    let byLine = Dictionary(uniqueKeysWithValues: offered.map { ($0.line, $0.micro) })
    let paste = "Iron 3.5 mg, Fineli\nIodine 12 µg, Fineli\nEnergy 336 kcal, Fineli"
    let r = FoodTables.readReviewed(paste, offered: byLine)
    #expect(r.kept.map(\.key) == ["iron"])
    #expect(r.kept.first?.source == "fineli:11005")
    #expect(r.text == "Iodine 12 µg\nEnergy 336 kcal")
    let parsed = Micros.parseLabelText(r.text)
    #expect(parsed.macros[.kcal] == 336)
    #expect(parsed.micros.first { $0.key == "iodine" }?.amount == 12)
    #expect(FoodTables.withoutSource("Vitamin C 4 mg, estimate") == "Vitamin C 4 mg")
    #expect(FoodTables.withoutSource("Vitamin C 4 mg") == "Vitamin C 4 mg")
  }

  @Test func macroLinesNameTheirSource() {
    #expect(
      FoodTables.macroLines([.kcal: 336, .protein: 11.08, .fat: 3.36], source: "Fineli") == [
        "Energy 336 kcal, Fineli", "Fat 3.36 g, Fineli", "Protein 11.08 g, Fineli",
      ])
  }

  @Test func profilesFoundByNameOrSearchWord() {
    let rye = FoodProfile(
      id: "rye-bread", nameFi: "Ruisleipä", nameEn: "Rye bread", search: "ruisleipa rye bread ruis", food: Self.food(.fineli, "2", [:]))
    #expect(FoodTables.rankProfiles([rye, Self.profile], query: "hiutale").map(\.id) == ["four-grain-flakes"])
    #expect(FoodTables.rankProfiles([Self.profile, rye], query: "rye").map(\.id) == ["rye-bread"])
    #expect(FoodTables.rankProfiles([rye], query: "").isEmpty)
  }
}
