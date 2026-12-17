import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  LABEL_DIFFERS,
  builtHash,
  checkCrosswalkRow,
  checkFiles,
  checkProfile,
  csvLine,
  fold,
  sourceHash,
  type CrosswalkRow,
  type Food,
  type Lookup,
  type Profile,
} from "./food-tables.mts";
import { checkOffRows, offRows } from "./food-tables-openfoodfacts.mts";

describe("food tables (Food plan step 2a)", () => {
  // The app's search file is generated from the CSVs and this script: a CSV
  // or script change without `npm run food:tables` would ship stale tables.
  it("FoodTables.sqlite is built from the current CSVs and script", () => {
    expect(builtHash()).toBe(sourceHash());
  });

  // The crosswalk's check and the app's label warnings must call the same
  // difference a conflict (the user's 10 % / 20 kcal / 2 g, 2026-12-07).
  it("uses HealthCore's label-differs rule", () => {
    const src = readFileSync("ios/Packages/HealthModules/Sources/HealthCore/FoodTables.swift", "utf8");
    const m = src.match(/static let labelDiffers = \(share: ([0-9.]+), kcal: ([0-9.]+), grams: ([0-9.]+)\)/);
    expect(m, "FoodTables.labelDiffers not found").not.toBeNull();
    expect({ share: Number(m![1]), kcal: Number(m![2]), grams: Number(m![3]) }).toEqual(LABEL_DIFFERS);
  });

  it("reads quoted USDA cells", () => {
    expect(csvLine('1;"Beef, trimmed to 0"" fat; raw";2.5')).toEqual(["1", 'Beef, trimmed to 0" fat; raw', "2.5"]);
    expect(csvLine("1;;3")).toEqual(["1", "", "3"]);
  });

  // HealthCore's FoodTables.fold must give the same text (FoodTablesTests).
  it("folds names for the search", () => {
    expect(fold("PÄÄRYNÄ, KUORINEEN")).toBe("paaryna kuorineen");
    expect(fold("Crème fraîche 35%")).toBe("creme fraiche 35");
  });
});

// A wrong link fills wrong values with nothing on screen to show it: every
// rule that keeps one out (Food plan step 2b).
describe("the crosswalk and the profiles (Food plan step 2b)", () => {
  const macros = (kcal: number, fat: number, carbs: number, protein: number) => ({
    "Energy kcal": String(kcal),
    "Total Fat g": String(fat),
    "Carbohydrates g": String(carbs),
    "Protein g": String(protein),
  });
  const foods: Record<string, Record<string, Food>> = {
    fineli: {
      "1": { "Name FI": "KAURAHIUTALE", "Name EN": "OAT FLAKES", ...macros(370, 7, 58, 13), "Iodine µg": "1", "Iron mg": "4" },
      "2": { "Name FI": "RIISI, KEITETTY", "Name EN": "RICE, BOILED", ...macros(130, 0.3, 28, 2.7) },
    },
    matvaretabellen: {
      m1: { "Name EN": "Oatmeal", ...macros(365, 7.2, 57, 13.5), "Iodine µg": "0.5" },
      m2: { "Name EN": "Oatmeal, cooked", ...macros(60, 1, 10, 2) },
    },
    usda: {
      u1: { "Name EN": "Cereals, oats, regular and quick, not fortified, dry", ...macros(379, 6.5, 57.6, 13.2) },
      u2: { "Name EN": "Rice, white, long-grain, regular, enriched, cooked", ...macros(130, 0.28, 28.2, 2.69) },
      u3: { "Name EN": "Oats", ...macros(389, 6.9, 55.7, 16.9) },
      u4: { "Name EN": "Cereals, oats, instant", ...macros(370, 7, 58, 13), "Biotin µg": "20" },
    },
  };
  const food: Lookup = (t, id) => foods[t][id];
  const row = (r: Partial<CrosswalkRow>): CrosswalkRow => ({
    fineli: "1",
    fineliName: "OAT FLAKES",
    state: "as sold",
    matvaretabellen: "",
    matvaretabellenName: "",
    matvaretabellenNotLinked: "",
    usda: "",
    usdaName: "",
    usdaNotLinked: "",
    ...r,
  });

  it("links a pair of the same food", () => {
    const r = checkCrosswalkRow(row({ matvaretabellen: "m1", matvaretabellenName: "Oatmeal" }), food);
    expect(r.errors).toEqual([]);
    expect(r.links).toEqual({ matvaretabellen: "m1" });
  });

  it("fails on an unknown ID or a name that isn't its ID's", () => {
    expect(checkCrosswalkRow(row({ fineli: "9" }), food).errors[0]).toMatch(/no such Fineli food/);
    expect(checkCrosswalkRow(row({ fineliName: "RYE" }), food).errors[0]).toMatch(/the name is "OAT FLAKES"/);
    expect(checkCrosswalkRow(row({ usda: "u9", usdaName: "Oats" }), food).errors[0]).toMatch(/no usda food u9/);
    expect(checkCrosswalkRow(row({ usda: "u3", usdaName: "Oat" }), food).errors[0]).toMatch(/is "Oats", not "Oat"/);
  });

  it("fails on another state, an enriched food or macros more than 10 % and 2 g apart", () => {
    expect(checkCrosswalkRow(row({ matvaretabellen: "m2", matvaretabellenName: "Oatmeal, cooked" }), food).errors[0]).toMatch(
      /is cooked, the row says as sold/,
    );
    const rice = row({ fineli: "2", fineliName: "RICE, BOILED", state: "cooked", usda: "u2", usdaName: foods.usda.u2["Name EN"] });
    expect(checkCrosswalkRow(rice, food).errors[0]).toMatch(/"enriched"/);
    // The Fineli name itself says the state: "raw" doesn't fit boiled rice.
    expect(checkCrosswalkRow({ ...rice, state: "raw", usda: "", usdaName: "" }, food).errors[0]).toMatch(/is cooked, the row says raw/);
    expect(checkCrosswalkRow(row({ usda: "u3", usdaName: "Oats" }), food).errors[0]).toMatch(/protein 16.9 against Fineli's 13/);
    // "Dry" oats are another state than oat flakes as sold.
    expect(checkCrosswalkRow(row({ usda: "u1", usdaName: foods.usda.u1["Name EN"] }), food).errors[0]).toMatch(/is dry/);
  });

  it("keeps a pair with its reason, not linked", () => {
    const r = checkCrosswalkRow(row({ usda: "u3", usdaName: "Oats", usdaNotLinked: "protein 16.9 g against 13 g" }), food);
    expect(r.errors).toEqual([]);
    expect(r.links).toEqual({});
  });

  const profile = (p: Partial<Profile>): Profile => ({
    fineli: "1",
    name: { fi: "Kaurahiutale", en: "Oat flakes" },
    search: ["kaura"],
    ...p,
  });
  const links = new Map([["1", { matvaretabellen: "m1", usda: "u4" }]]);

  it("takes a profile's names from Fineli", () => {
    expect(checkProfile("oat-flakes", profile({}), food, links)).toEqual([]);
    expect(checkProfile("oat-flakes", profile({ name: { fi: "Aamupuuro", en: "Oat flakes" } }), food, links)[0]).toMatch(
      /has words Fineli 1 hasn't \(aamupuuro\)/,
    );
    expect(checkProfile("Oat flakes", profile({}), food, links)[0]).toMatch(/file name/);
    expect(checkProfile("oat-flakes", profile({ fineli: "2" }), food, links)[0]).toMatch(/has words/);
    expect(checkProfile("oat-flakes", profile({}), food, new Map())[0]).toMatch(/no row in crosswalk.csv/);
  });

  it("fails on an estimate for a nutrient a linked table has", () => {
    const est = (nutrient: string) => profile({ estimates: [{ nutrient, amount: 20, unit: "µg", study: "A study" }] });
    // Biotin is in no real table; here the linked USDA food has it.
    expect(checkProfile("oat-flakes", est("Biotin"), food, links)[0]).toMatch(/a linked table has it \(usda has Biotin µg\)/);
    expect(checkProfile("oat-flakes", est("Biotin"), food, new Map([["1", {}]]))).toEqual([]);
    expect(checkProfile("oat-flakes", est("Iron"), food, new Map([["1", {}]]))[0]).toMatch(/fineli has Iron mg/);
    expect(
      checkProfile("oat-flakes", profile({ estimates: [{ nutrient: "Biotin", amount: 20, unit: "µg", study: "" }] }), food, new Map([["1", {}]])),
    ).toEqual(["food-profiles/oat-flakes.json: estimate Biotin: name its study"]);
  });

  it("takes a nutrient from another table only from a linked food that has it", () => {
    const prefer = (table: "matvaretabellen" | "usda", nutrient = "Iodine µg") =>
      profile({ prefer: [{ nutrient, table, because: "Fortified in Finland" }] });
    expect(checkProfile("oat-flakes", prefer("matvaretabellen"), food, links)).toEqual([]);
    expect(checkProfile("oat-flakes", prefer("usda"), food, links)[0]).toMatch(/that food has no value for it/);
    expect(checkProfile("oat-flakes", prefer("matvaretabellen"), food, new Map([["1", {}]]))[0]).toMatch(/no linked matvaretabellen food/);
  });

  // The committed files themselves: `npm run food:tables` refuses to build
  // from a failing one, and this keeps a hand edit from slipping by.
  it("the committed crosswalk and profiles pass", () => {
    expect(() => checkFiles()).not.toThrow();
  });
});

// A wrong row links a barcode's ingredient to a wrong food (Food plan step 3).
describe("the Open Food Facts list (Food plan step 3)", () => {
  const names: Record<string, Record<string, string>> = { fineli: { "1": "SUGAR" }, matvaretabellen: { "06.542": "Mango, raw" } };
  const name = (t: string, c: string) => names[t]?.[c];
  const rows = (...lines: string[]) =>
    offRows(
      ["Kind", "Open Food Facts ID", "Table", "ID", "Name"],
      lines.map((l) => l.split(";")),
    );

  it("passes good rows", () => {
    expect(
      checkOffRows(rows("ingredient;en:sugar;fineli;1;SUGAR", "ingredient;en:mango;matvaretabellen;06.542;Mango, raw", "ingredient;en:water;skip;;", "category;en:sugars;fineli;1;SUGAR"), name),
    ).toEqual([]);
  });

  it("refuses a wrong ID, name, id or kind", () => {
    const errors = checkOffRows(
      rows(
        "ingredient;en:sugar;fineli;2;SUGAR",
        "ingredient;en:cane-sugar;fineli;1;HONEY",
        "ingredient;En:Sugar;fineli;1;SUGAR",
        "ingredient;en:sugar;fineli;1;SUGAR",
        "category;en:water;skip;;",
        "ingredient;en:salt;skip;79;SALT",
        "food;en:oats;usda;1;Oats",
      ),
      name,
    );
    expect(errors).toEqual([
      "openfoodfacts.csv line 2 (en:sugar): no such fineli food 2",
      'openfoodfacts.csv line 3 (en:cane-sugar): fineli 1 is "SUGAR", not "HONEY"',
      "openfoodfacts.csv line 4 (En:Sugar): not an Open Food Facts id",
      "openfoodfacts.csv line 5 (en:sugar): listed twice",
      "openfoodfacts.csv line 6 (en:water): a category maps to a food",
      "openfoodfacts.csv line 7 (en:salt): a skip row names no food",
      "openfoodfacts.csv line 8 (en:oats): kind must be ingredient or category",
      "openfoodfacts.csv line 8 (en:oats): no such usda food 1",
    ]);
  });

  it("refuses a wrong header", () => {
    expect(() => offRows(["Kind", "ID"], [])).toThrow(/the header must be/);
  });
});
