// What the demo woman eats (docs/demo-mode-plan.md, "The made-up woman"):
// vegetarian, mostly plants, eggs, dairy on 2–3 days a week and fish about
// once a week. Each food is a Fineli food by its code (looked up in the
// bundled food tables); each dish's grams are for a plain day and are
// scaled to each day's calories. Made up, not from studies.
import Foundation

/// A food from Fineli under a short name. `usda`: the same food in USDA's
/// table (its FDC id, in the same state: dry to dry, cooked to cooked), for
/// what Fineli doesn't list, the amino acids but tryptophan above all; nil
/// where USDA has no such food (oat drink, muesli, cooked soy mince, pulled
/// oats, halloumi), where its protein is further from Fineli's than the
/// crosswalk allows (10 % or 2 g: crispbread, quinoa, almonds, pumpkin seeds,
/// soy sauce, cottage cheese), or with nothing to add (salt). Hand picks, 12
/// of them outside the crosswalk's kcal, fat or carbs: decisions.md 2026-11-29.
struct DemoFood {
  let key: String
  let code: String
  let name: String
  let usda: String?

  init(key: String, code: String, name: String, usda: String? = nil) {
    self.key = key
    self.code = code
    self.name = name
    self.usda = usda
  }
}

/// A meal: its name (what's in it) and its foods' keys and grams.
struct DemoDish {
  let name: String
  let items: [(String, Double)]
}

enum DemoMenu {
  static let foods: [DemoFood] = [
    DemoFood(key: "oats", code: "153", name: "Oat flakes", usda: "173904"),
    DemoFood(key: "oatDrink", code: "30209", name: "Oat drink (calcium, vitamins)"),
    DemoFood(key: "soyDrink", code: "30207", name: "Soy drink (calcium)", usda: "172446"),
    DemoFood(key: "soyProtein", code: "34996", name: "Soy protein powder", usda: "174276"),
    DemoFood(key: "blueberries", code: "442", name: "Blueberries", usda: "171711"),
    DemoFood(key: "strawberries", code: "447", name: "Strawberries", usda: "167762"),
    DemoFood(key: "raspberries", code: "448", name: "Raspberries", usda: "167755"),
    DemoFood(key: "banana", code: "11049", name: "Banana", usda: "173944"),
    DemoFood(key: "apple", code: "28916", name: "Apple", usda: "171688"),
    DemoFood(key: "avocado", code: "11057", name: "Avocado", usda: "171705"),
    DemoFood(key: "muesli", code: "29785", name: "Muesli"),
    DemoFood(key: "rye", code: "1331", name: "Rye bread", usda: "172684"),
    DemoFood(key: "crispbread", code: "29771", name: "Rye crispbread"),
    DemoFood(key: "tortilla", code: "30186", name: "Wheat tortilla", usda: "167535"),
    DemoFood(key: "rice", code: "156", name: "White rice (dry)", usda: "169756"),
    DemoFood(key: "pasta", code: "121", name: "Pasta (dry)", usda: "168927"),
    DemoFood(key: "quinoa", code: "31175", name: "Quinoa (dry)"),
    DemoFood(key: "couscous", code: "29208", name: "Couscous (dry)", usda: "169699"),
    DemoFood(key: "potato", code: "205", name: "Potato", usda: "170026"),
    DemoFood(key: "sweetPotato", code: "30223", name: "Sweet potato", usda: "168482"),
    DemoFood(key: "egg", code: "8513", name: "Boiled egg", usda: "173424"),
    DemoFood(key: "tofu", code: "35619", name: "Tofu (firm)", usda: "172475"),
    DemoFood(key: "tempeh", code: "31249", name: "Tempeh", usda: "174272"),
    DemoFood(key: "soyMince", code: "33026", name: "Soy mince (cooked)"),
    DemoFood(key: "pulledOats", code: "34909", name: "Pulled oats"),
    DemoFood(key: "lentils", code: "31219", name: "Red lentils (dry)", usda: "174284"),
    DemoFood(key: "chickpeas", code: "11089", name: "Chickpeas (cooked)", usda: "173800"),
    DemoFood(key: "kidneyBeans", code: "31214", name: "Kidney beans (cooked)", usda: "175194"),
    DemoFood(key: "hummus", code: "34666", name: "Hummus", usda: "172454"),
    DemoFood(key: "peanut", code: "34667", name: "Peanut butter", usda: "172469"),
    DemoFood(key: "almonds", code: "379", name: "Almonds"),
    DemoFood(key: "pumpkinSeeds", code: "31211", name: "Pumpkin seeds"),
    DemoFood(key: "broccoli", code: "324", name: "Broccoli", usda: "170379"),
    DemoFood(key: "kale", code: "326", name: "Kale", usda: "168421"),
    DemoFood(key: "pepper", code: "386", name: "Red pepper", usda: "170108"),
    DemoFood(key: "tomato", code: "352", name: "Tomato", usda: "170457"),
    DemoFood(key: "cucumber", code: "346", name: "Cucumber", usda: "168409"),
    DemoFood(key: "coconutMilk", code: "29014", name: "Coconut milk", usda: "170173"),
    DemoFood(key: "soySauce", code: "31", name: "Soy sauce"),
    DemoFood(key: "chocolate", code: "32", name: "Dark chocolate", usda: "170271"),
    // Her cooking salt (2026-11-29: every food unsalted left her at about
    // 0.8 g sodium a day). Without iodine, so iodine stays Micronutrient
    // intake's one line short of data (Fineli: 5 µg per 100 g and 0 kcal,
    // so it adds no coverage).
    DemoFood(key: "salt", code: "79", name: "Salt"),
    // Dairy and fish, only on their days.
    DemoFood(key: "skyr", code: "34585", name: "Skyr (plain)", usda: "170903"),
    DemoFood(key: "cottage", code: "649", name: "Cottage cheese"),
    DemoFood(key: "halloumi", code: "33465", name: "Halloumi"),
    DemoFood(key: "salmon", code: "871", name: "Salmon fillet", usda: "175167"),
  ]

  /// Plant breakfasts; the first is the saved meal (Food → Meals).
  static let breakfasts = [
    DemoDish(
      name: "Protein porridge",
      items: [("oats", 60), ("oatDrink", 250), ("soyProtein", 20), ("blueberries", 80)]),
    DemoDish(name: "Eggs on rye bread", items: [("egg", 120), ("rye", 70), ("cucumber", 60)]),
    DemoDish(name: "Tofu scramble and rye bread", items: [("tofu", 150), ("rye", 60), ("pepper", 80)]),
  ]
  /// The salt by how salty the rest already is: less with soy sauce or
  /// seasoned pulled oats.
  static let mains = [
    DemoDish(
      name: "Tofu stir-fry and rice", items: [("tofu", 180), ("rice", 70), ("broccoli", 150), ("soySauce", 10), ("salt", 1)]),
    DemoDish(
      name: "Lentil and soy bolognese",
      items: [("soyMince", 120), ("lentils", 40), ("pasta", 70), ("tomato", 150), ("salt", 2)]),
    DemoDish(
      name: "Chickpea curry and rice", items: [("chickpeas", 220), ("rice", 60), ("coconutMilk", 50), ("kale", 50), ("salt", 2)]),
    DemoDish(
      name: "Bean chili with pulled oats",
      items: [("kidneyBeans", 150), ("pulledOats", 100), ("rice", 50), ("pepper", 80), ("tomato", 120), ("salt", 1)]),
    DemoDish(
      name: "Tempeh and quinoa bowl",
      items: [("tempeh", 120), ("quinoa", 60), ("sweetPotato", 150), ("kale", 50), ("salt", 1.5)]),
    DemoDish(
      name: "Soy mince tacos", items: [("soyMince", 150), ("tortilla", 80), ("pepper", 80), ("avocado", 50), ("salt", 1.5)]),
  ]
  static let snacks = [
    DemoDish(name: "Soy protein shake", items: [("soyProtein", 30), ("soyDrink", 250)]),
    DemoDish(name: "Apple and peanut butter", items: [("apple", 150), ("peanut", 20)]),
    DemoDish(name: "Crispbread and hummus", items: [("crispbread", 30), ("hummus", 60)]),
    DemoDish(name: "Banana and almonds", items: [("banana", 120), ("almonds", 20)]),
    DemoDish(name: "Strawberries and pumpkin seeds", items: [("strawberries", 150), ("pumpkinSeeds", 20)]),
  ]
  static let chocolate = DemoDish(name: "Dark chocolate", items: [("chocolate", 30)])

  /// A dairy day has one of these in its breakfast, lunch or snack.
  static let dairyBreakfast = DemoDish(name: "Skyr and muesli", items: [("skyr", 200), ("muesli", 50), ("banana", 100)])
  static let dairyMain = DemoDish(
    name: "Halloumi and couscous salad",
    items: [("halloumi", 80), ("couscous", 60), ("chickpeas", 100), ("cucumber", 80), ("tomato", 100)])
  static let dairySnack = DemoDish(name: "Cottage cheese and raspberries", items: [("cottage", 200), ("raspberries", 80)])
  /// A fish day's dinner.
  static let fishMain = DemoDish(
    name: "Salmon and potatoes", items: [("salmon", 150), ("potato", 250), ("cucumber", 80), ("salt", 1.5)])

  /// Dinners out, about one in two weeks, and Christmas Eve's (review, 2026-11-29).
  static let restaurant = [
    DemoDish(name: "Salmon sushi", items: [("rice", 100), ("salmon", 80), ("cucumber", 40), ("soySauce", 10)]),
    DemoDish(
      name: "Falafel plate",
      items: [("chickpeas", 200), ("hummus", 60), ("tortilla", 80), ("tomato", 80), ("cucumber", 60), ("salt", 1.5)]),
  ]
  static let christmasDinner = DemoDish(
    name: "Christmas dinner",
    items: [("salmon", 120), ("potato", 200), ("sweetPotato", 150), ("kale", 40), ("chocolate", 30), ("salt", 2)])

  /// Foods logged in steps: whole pieces (two eggs, two tortillas), salt by
  /// the half gram so a scaled pinch doesn't round up to 5 g.
  static let pieceGrams: [String: Double] = ["egg": 60, "tortilla": 40, "salt": 0.5]

  /// Today's breakfast, before the morning's gym (the user's words, 2026-11-29):
  /// carb-heavy, by Fineli about 30 g protein, 51 g carbs and 4 g fat.
  static let todayBreakfast = DemoDish(
    name: "Skyr, oats and banana", items: [("oats", 45), ("skyr", 150), ("banana", 100), ("soyProtein", 8)])
  /// Today's lunch and snack at the menu's portions, so by 16:04 her calories
  /// and protein are a little over half the day's (the user's words, 2026-11-29).
  static let todayLunch = mains[4]
  static let todaySnack = snacks[1]

  /// The last week's dishes (2026-11-29): no rice, eggs, tofu, fish or
  /// dairy, so Micronutrient intake's 7 days show selenium at about half.
  /// Enough of each that none comes round two days running (2026-11-29: one
  /// main was eaten 9 days in a row): selenium comes from the grains and
  /// legumes Fineli gives little of (tempeh 0, soy mince 1.3, pulled oats 2,
  /// potato 0.6 µg per 100 g).
  static let lowSeleniumBreakfasts = [
    breakfasts[0],
    DemoDish(name: "Rye bread, hummus and avocado", items: [("rye", 70), ("hummus", 60), ("avocado", 50), ("tomato", 80)]),
    DemoDish(
      name: "Peanut butter rye bread and banana",
      items: [("rye", 70), ("peanut", 20), ("banana", 100), ("soyDrink", 250)]),
  ]
  static let lowSeleniumMains = [
    mains[1], mains[4], mains[5],
    DemoDish(
      name: "Bean chili with pulled oats and potato",
      items: [("kidneyBeans", 150), ("pulledOats", 100), ("potato", 200), ("pepper", 80), ("tomato", 120), ("salt", 1)]),
    DemoDish(
      name: "Tempeh and chickpea curry with potato",
      items: [("tempeh", 100), ("chickpeas", 150), ("potato", 200), ("coconutMilk", 50), ("tomato", 100), ("salt", 2)]),
    DemoDish(
      name: "Pulled oats wraps",
      items: [("pulledOats", 120), ("tortilla", 80), ("hummus", 40), ("pepper", 80), ("cucumber", 60)]),
    DemoDish(
      name: "Lentil and potato soup with rye bread",
      items: [("lentils", 70), ("potato", 200), ("tomato", 150), ("rye", 60), ("pumpkinSeeds", 15), ("salt", 1.5)]),
  ]
  static let lowSeleniumSnacks = Array(snacks.dropFirst())

  static let dairyDaysPerWeek = 2.5
  static let fishDaysPerWeek = 1.0
}
