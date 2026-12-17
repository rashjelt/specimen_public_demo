import { readFileSync } from "node:fs";
import { describe, it, expect } from "vitest";
import { convert, FI_EN, makeMicro, MICRO_DEFS } from "./micros";

describe("makeMicro", () => {
  it("maps English and Finnish label names to one key and unit", () => {
    expect(makeMicro("Vitamin C", 12, "mg")).toEqual({ key: "vitamin_c", name: "Vitamin C", unit: "mg", amount: 12 });
    expect(makeMicro("C-vitamiini", 12, "mg")?.key).toBe("vitamin_c");
    expect(makeMicro("Rauta", 3, "mg")?.key).toBe("iron");
    expect(makeMicro("Thiamin (B1)", 0.4, "mg")?.key).toBe("thiamin");
  });

  it("converts to the catalogue unit", () => {
    expect(makeMicro("Calcium", 0.12, "g")?.amount).toBeCloseTo(120); // g → mg
    expect(makeMicro("Vitamin D", 400, "IU")?.amount).toBe(10); // IU → µg
    expect(makeMicro("Vitamin B12", 2.4, "mcg")?.unit).toBe("µg");
    expect(makeMicro("Vitamin A", 100, "IU")).toBeNull(); // ambiguous conversion
  });

  it("keeps unknown nutrients as custom entries with their unit", () => {
    expect(makeMicro("Lutein", 2, "mg")).toEqual({ key: "x_lutein_mg", name: "Lutein", unit: "mg", amount: 2 });
  });

  it("rejects invalid amounts", () => {
    expect(makeMicro("Iron", -1, "mg")).toBeNull();
    expect(makeMicro("Iron", Number.NaN, "mg")).toBeNull();
  });

  it("converts between mass units", () => {
    expect(convert(1, "g", "mg")).toBe(1000);
    expect(convert(500, "µg", "mg")).toBe(0.5);
    expect(convert(1, "kcal", "mg")).toBeNull();
  });
});

describe("Finnish names", () => {
  it("matches inflected and reordered Finnish label names", () => {
    expect(makeMicro("Rautaa", 3, "mg")?.key).toBe("iron");
    expect(makeMicro("kalsiumia", 120, "mg")?.key).toBe("calcium");
    expect(makeMicro("Seleeniä", 10, "µg")?.key).toBe("selenium");
    expect(makeMicro("D-vitamiinia", 2, "µg")?.key).toBe("vitamin_d");
    expect(makeMicro("Vitamiini D", 2, "µg")?.key).toBe("vitamin_d");
    expect(makeMicro("B12 vitamiini", 1, "µg")?.key).toBe("vitamin_b12");
    expect(makeMicro("Omega-3-rasvahappoja", 1, "g")?.name).toBe("Omega-3");
  });

  it("saves custom Finnish nutrients under an English name", () => {
    expect(makeMicro("Beetakaroteeni", 500, "µg")).toEqual({
      key: "x_beta_carotene_ug",
      name: "Beta-carotene",
      unit: "µg",
      amount: 500,
    });
    expect(makeMicro("Luteiinia", 2, "mg")).toEqual({ key: "x_lutein_mg", name: "Lutein", unit: "mg", amount: 2 });
  });
});

describe("name variants", () => {
  it("bracketed and short vitamin names match the catalogue", () => {
    const keys = [
      "Niacin (Vitamin B3)",
      "Folate (Vitamin B9)",
      "Vitamin B9",
      "Vitamin B7",
      "Vitamin D (D2)",
      "Vitamin K1",
      "Vitamin A (RAE)",
      "Pantothenic Acid (Vitamin B5)",
      "Thiamin (Vitamin B1)",
    ].map((n) => makeMicro(n, 1, "mg")?.key);
    expect(keys).toEqual(["niacin", "folate", "folate", "biotin", "vitamin_d", "vitamin_k", "vitamin_a", "pantothenic_acid", "thiamin"]);
    expect(makeMicro("Vitamin K", 1, "µg")?.key).toBe("vitamin_k");
  });

  it("a unit in brackets isn't read as a mineral symbol", () => {
    expect(makeMicro("Choline (mg)", 5, "mg")?.key).not.toBe("magnesium");
    expect(makeMicro("Cholecalciferol (Vitamin D3)", 2, "µg")?.key).toBe("vitamin_d");
  });

  it("every trans fat spelling is one line; starch too", () => {
    for (const n of ["Trans fat", "Trans fats", "Trans fatty acids", "of which trans fat", "transrasvat", "joista transrasvoja", "Transrasvahappoja", "Trans-fat"])
      expect(makeMicro(n, 0.1, "g")?.key).toBe("trans_fat");
    expect(makeMicro("tärkkelys", 20, "g")?.key).toBe("starch");
  });
});

// The food tables are built with this catalogue and read on the phone with
// HealthCore's: a nutrient or translation added to one only would give a
// table column a key the phone doesn't know.
describe("the same catalogue as the phone's Micros.swift", () => {
  const swift = readFileSync("ios/Packages/HealthModules/Sources/HealthCore/Micros.swift", "utf8");

  it("the same nutrients, names, units and aliases in the same order", () => {
    const defsBlock = swift.slice(swift.indexOf("static let defs"), swift.indexOf("// MARK: Regex helpers"));
    // An entry may span lines (folate); Swift allows a trailing comma, JSON doesn't.
    const phone = [...defsBlock.matchAll(/\bd\(([\s\S]*?\])\s*\)/g)].map((m) => {
      const [key, name, unit, aliases = []] = JSON.parse(`[${m[1].replace(/,\s*\]/g, "]")}]`);
      return { key, name, unit, aliases };
    });
    expect(phone.length).toBeGreaterThan(30);
    expect(phone).toEqual(MICRO_DEFS);
  });

  it("the same Finnish → English names", () => {
    const block = swift.slice(swift.indexOf("static let fiEn"), swift.indexOf("for (fi, en) in pairs"));
    const phone = Object.fromEntries([...block.matchAll(/\("([^"]+)", "([^"]+)"\)/g)].map((m) => [m[1], m[2]]));
    expect(phone).toEqual(FI_EN);
  });
});
