import Testing

@testable import HealthCore

/// Ingredient duplicates and dragged list orders (2026-11-11).
@Suite struct FoodEditTests {
  @Test func aNameRepeatsAnotherIgnoringCaseAndSpaces() {
    let names = [(id: "a", name: FoodName("Margarine")), (id: "b", name: FoodName("Oat flakes  Pirkka"))]
    func dup(_ n: String, except: String? = nil) -> String? { FoodNames.duplicate(of: FoodName(n), in: names, except: except) }
    #expect(dup("  margarine ") == "a")
    #expect(dup("OAT FLAKES pirkka") == "b")
    #expect(dup("Margarine light") == nil)
    #expect(dup("Margarine", except: "a") == nil)
    #expect(dup("   ") == nil)
    // Letters stay as typed: ä isn't a.
    #expect(dup("Märgarine") == nil)
  }

  /// English only (2026-11-16): the same name with another brand is another
  /// food; no brand counts as one brand.
  @Test func aDuplicateIsTheSameNameAndBrand() {
    let names = [
      (id: "a", name: FoodName("Fat-free yoghurt", brand: "Brand A")),
      (id: "b", name: FoodName("Oat flakes")),
    ]
    func dup(_ n: FoodName) -> String? { FoodNames.duplicate(of: n, in: names) }
    #expect(dup(FoodName("fat-free  yoghurt", brand: " brand a ")) == "a")
    #expect(dup(FoodName("Fat-free yoghurt", brand: "Brand B")) == nil)
    #expect(dup(FoodName("Fat-free yoghurt")) == nil)
    #expect(dup(FoodName("Oat flakes", brand: "")) == "b")
    #expect(dup(FoodName("Oat flakes", brand: "Brand A")) == nil)
    // A brand alone isn't a name.
    #expect(dup(FoodName(" ", brand: "Brand A")) == nil)
  }

  /// One-line places: "Name (Brand)"; rows take the parts.
  @Test func aTitleIsTheNameWithItsBrand() {
    let yoghurt = FoodName(" Fat-free plain yoghurt ", brand: " Kotimaista ")
    #expect(yoghurt.title == "Fat-free plain yoghurt (Kotimaista)")
    #expect(yoghurt.plain == "Fat-free plain yoghurt" && yoghurt.shownBrand == "Kotimaista")
    #expect(FoodName("Oat flakes", brand: " ").title == "Oat flakes")
    #expect(FoodName("Oat flakes", brand: " ").shownBrand == nil)
    #expect(FoodName("Oat flakes").title == "Oat flakes")
    #expect(FoodName("", brand: "Valio").title == "Valio")
  }

  @Test func aSearchFindsTheNameAndTheBrand() {
    let yoghurt = FoodName("Fat-free yoghurt", brand: "Kotimaista")
    for needle in ["YOGHURT", "kotimaista", "  ", "fat-free  yog"] { #expect(yoghurt.matches(needle)) }
    #expect(!yoghurt.matches("valio"))
    #expect(!FoodName("Oats").matches("kaura"))
  }

  @Test func aDraggedOrderRenumbersTheListOnly() {
    let items = [
      RoutineItem(id: "1", routine: "am", position: 0, ref: .product("a")),
      RoutineItem(id: "2", routine: "am", position: 1, ref: .product("b")),
      RoutineItem(id: "3", routine: "am", position: 2, ref: .product("c")),
      RoutineItem(id: "4", routine: "pm", position: 0, ref: .product("d")),
    ]
    let moved = Routine.withOrder(items, "am", ids: ["3", "1"])
    #expect(moved.map(\.id) == ["3", "1", "2"])
    #expect(moved.map(\.position) == [0, 1, 2])
    #expect(Routine.listOf(moved, "am").map(\.id) == ["3", "1", "2"])
  }
}
