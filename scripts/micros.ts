/**
 * The nutrient catalogue for `food-tables.mts`: a column's nutrient name
 * ("Iron mg", "C-vitamiini") → its canonical key and unit, with English and
 * Finnish label names as aliases (inflected label forms like "rautaa" match
 * too). Common Finnish names outside the catalogue are translated, so
 * everything is saved in English. Amounts are converted to the catalogue
 * unit. The phone's copy is HealthCore `Micros.swift`; `micros.test.ts`
 * fails when the two lists differ.
 */

export type MicroUnit = "g" | "mg" | "µg";

export interface MicroDef {
  key: string;
  name: string;
  unit: MicroUnit;
  aliases: string[];
}

/** One nutrient amount per 100 g / 100 ml (or absolute, after scaling). */
export type Micro = {
  key: string;
  name: string;
  unit: string;
  amount: number;
};

const d = (key: string, name: string, unit: MicroUnit, aliases: string[] = []): MicroDef => ({
  key,
  name,
  unit,
  aliases,
});

/** Order = display order. Aliases are matched case-insensitively. */
export const MICRO_DEFS: MicroDef[] = [
  // Other label lines (EU Regulation 1169/2011 order)
  d("saturated_fat", "Saturated fat", "g", ["saturates", "of which saturates", "saturated fatty acids", "tyydyttyneet", "tyydyttyneitä", "joista tyydyttyneitä", "tyydyttyneet rasvahapot", "tyydyttyneet rasvat", "tyydyttyneitä rasvoja", "tyydyttynyt rasva"]),
  d("mufa", "Monounsaturated fat", "g", ["monounsaturates", "monounsaturated fatty acids", "kertatyydyttymättömät", "kertatyydyttymättömiä", "kertatyydyttymättömät rasvahapot", "kertatyydyttymättömät rasvat", "kertatyydyttymättömiä rasvoja"]),
  d("pufa", "Polyunsaturated fat", "g", ["polyunsaturates", "polyunsaturated fatty acids", "monityydyttymättömät", "monityydyttymättömiä", "monityydyttymättömät rasvahapot", "monityydyttymättömät rasvat", "monityydyttymättömiä rasvoja"]),
  d("trans_fat", "Trans fat", "g", ["trans fats", "trans fatty acids", "trans", "transrasva", "transrasvat", "transrasvoja", "transrasvahapot", "transrasvahappoja", "transrasvahappo"]),
  d("sugars", "Sugars", "g", ["of which sugars", "sugar", "sokeri", "sokerit", "joista sokereita", "sokereita"]),
  d("starch", "Starch", "g", ["starches", "tärkkelys", "tärkkelystä", "tärkkelykset"]),
  d("salt", "Salt", "g", ["suola"]),
  d("sodium", "Sodium", "mg", ["na", "natrium"]),
  // Vitamins
  d("vitamin_a", "Vitamin A", "µg", ["a-vitamiini", "vit a", "retinol", "retinoli"]),
  d("vitamin_d", "Vitamin D", "µg", ["d-vitamiini", "vit d", "d3", "vitamin d3", "d3-vitamiini", "d2", "vitamin d2"]),
  d("vitamin_e", "Vitamin E", "mg", ["e-vitamiini", "vit e", "tokoferoli"]),
  d("vitamin_k", "Vitamin K", "µg", ["k-vitamiini", "vit k", "k1", "vitamin k1", "phylloquinone", "fyllokinoni"]),
  d("vitamin_c", "Vitamin C", "mg", ["c-vitamiini", "vit c", "ascorbic acid", "askorbiinihappo"]),
  d("thiamin", "Thiamin (B1)", "mg", ["thiamine", "b1", "vitamin b1", "tiamiini", "b1-vitamiini"]),
  d("riboflavin", "Riboflavin (B2)", "mg", ["b2", "vitamin b2", "riboflaviini", "b2-vitamiini"]),
  d("niacin", "Niacin (B3)", "mg", ["b3", "vitamin b3", "niasiini", "b3-vitamiini"]),
  d("pantothenic_acid", "Pantothenic acid (B5)", "mg", ["b5", "vitamin b5", "pantoteenihappo", "b5-vitamiini"]),
  d("vitamin_b6", "Vitamin B6", "mg", ["b6", "b6-vitamiini", "pyridoksiini"]),
  d("biotin", "Biotin (B7)", "µg", ["b7", "biotiini", "b7-vitamiini"]),
  // Methylfolate counts 1 : 1 as folate (as on the phone).
  d("folate", "Folate (B9)", "µg", ["folic acid", "b9", "folaatti", "foolihappo", "b9-vitamiini", "l-methylfolate", "methylfolate", "l-5-mthf", "5-mthf", "levomefolate", "levomefolic acid", "metyylifolaatti"]),
  d("vitamin_b12", "Vitamin B12", "µg", ["b12", "b12-vitamiini", "cobalamin", "kobalamiini"]),
  // Minerals
  d("potassium", "Potassium", "mg", ["k", "kalium"]),
  d("chloride", "Chloride", "mg", ["kloridi"]),
  d("calcium", "Calcium", "mg", ["ca", "kalsium"]),
  d("phosphorus", "Phosphorus", "mg", ["p", "fosfori"]),
  d("magnesium", "Magnesium", "mg", ["mg"]),
  d("iron", "Iron", "mg", ["fe", "rauta"]),
  d("zinc", "Zinc", "mg", ["zn", "sinkki"]),
  d("copper", "Copper", "mg", ["cu", "kupari"]),
  d("manganese", "Manganese", "mg", ["mn", "mangaani"]),
  d("fluoride", "Fluoride", "mg", ["fluori", "fluoridi"]),
  d("selenium", "Selenium", "µg", ["se", "seleeni"]),
  d("chromium", "Chromium", "µg", ["cr", "kromi"]),
  d("molybdenum", "Molybdenum", "µg", ["mo", "molybdeeni"]),
  d("iodine", "Iodine", "µg", ["i", "jodi"]),
  // Other
  d("omega3", "Omega-3", "g", ["omega 3", "omega-3 fatty acids", "omega-3-rasvahapot", "omega-3-rasvahappoja"]),
  d("cholesterol", "Cholesterol", "mg", ["kolesteroli"]),
  d("caffeine", "Caffeine", "mg", ["kofeiini"]),
  // Intake log only (Substances): never on food labels.
  d("nicotine", "Nicotine", "mg", ["nikotiini"]),
];

/** Lower case, no "." or ":", hyphens as spaces ("D-vitamiini" = "d vitamiini"). */
const norm = (s: string) =>
  s
    .toLowerCase()
    .replace(/[.:]/g, "")
    .replace(/[-–]/g, " ")
    .replace(/\s+/g, " ")
    .trim();

const BY_NAME = new Map<string, MicroDef>();
for (const def of MICRO_DEFS) {
  for (const n of [def.key, def.name, ...def.aliases]) BY_NAME.set(norm(n), def);
  BY_NAME.set(norm(def.name.replace(/\s*\(.*\)/, "")), def);
}

/**
 * Finnish names of common label lines outside the catalogue → English, so
 * custom entries are saved in English too.
 */
export const FI_EN: Record<string, string> = {
  beetakaroteeni: "Beta-carotene",
  luteiini: "Lutein",
  lykopeeni: "Lycopene",
  koliini: "Choline",
  kreatiini: "Creatine",
  tauriini: "Taurine",
  inositoli: "Inositol",
  karnitiini: "Carnitine",
  "l karnitiini": "L-carnitine",
  "omega 6": "Omega-6",
  "omega 6 rasvahapot": "Omega-6",
  "omega 9": "Omega-9",
  linolihappo: "Linoleic acid",
  alfalinoleenihappo: "Alpha-linolenic acid",
  "alfa linoleenihappo": "Alpha-linolenic acid",
  kasvisterolit: "Plant sterols",
  kasvistanolit: "Plant stanols",
  laktoosi: "Lactose",
  polyolit: "Polyols",
  glukoosi: "Glucose",
  fruktoosi: "Fructose",
  sakkaroosi: "Sucrose",
  maltoosi: "Maltose",
  galaktoosi: "Galactose",
  "lisätty sokeri": "Added sugar",
  "lisätyt sokerit": "Added sugars",
  boori: "Boron",
  pii: "Silicon",
  nikkeli: "Nickel",
  vanadiini: "Vanadium",
};
const FI_EN_NORM = new Map(Object.entries(FI_EN).map(([fi, en]) => [norm(fi), en]));

/**
 * Spellings to try for a name: as written, without its bracket ("Niacin
 * (Vitamin B3)", "Vitamin D (D2)"), the bracket alone only when it names a
 * vitamin ("Cholecalciferol (Vitamin D3)"; never "Choline (mg)" → Mg), "vitamiini D" → "d
 * vitamiini", without a Finnish partitive ending ("rautaa" → "rauta",
 * "kalsiumia" → "kalsium", "seleeniä" → "seleeni"), and last "Vitamin B9" →
 * "b9" (only a letter with a number, so "Vitamin K" never becomes "k").
 */
function candidates(name: string): string[] {
  const n = norm(name);
  const out = [n];
  // Label prefixes: "of which sugars", "josta tyydyttyneet", "Total Sugars".
  const bare = n.replace(/^(of which|joista|josta|which|total|kokonais)\s+/, "");
  if (bare !== n && bare !== "") out.push(bare);
  const bracket = n.match(/^(.*?)\s*\((.*)\)\s*$/);
  if (bracket) {
    out.push(bracket[1]);
    if (/^vitamin /.test(bracket[2])) out.push(bracket[2]);
  }
  for (const c of [...out]) {
    const vit = c.match(/^vitamiini (\w+)$/);
    if (vit) out.push(`${vit[1]} vitamiini`);
  }
  for (const c of [...out]) {
    if (c.length < 4) continue;
    if (/i[aä]$/.test(c)) out.push(c.slice(0, -2));
    if (/[aä]$/.test(c)) out.push(c.slice(0, -1));
  }
  for (const c of [...out]) {
    const short = c.match(/^vitamin ([a-z]\d+)$/);
    if (short) out.push(short[1]);
  }
  return out.filter((c) => c !== "");
}

export function findMicroDef(name: string): MicroDef | null {
  for (const c of candidates(name)) {
    const def = BY_NAME.get(c);
    if (def) return def;
  }
  return null;
}

/** English name for a nutrient outside the catalogue (Finnish translated, else as written). */
function englishName(name: string): string {
  for (const c of candidates(name)) {
    const en = FI_EN_NORM.get(c);
    if (en) return en;
  }
  return name.trim();
}

/** Normalise a unit spelling: mcg/ug/μg → µg. Unknown units pass through. */
function normUnit(u: string): string {
  const t = u.trim().toLowerCase();
  if (t === "mcg" || t === "ug" || t === "μg" || t === "µg") return "µg";
  if (t === "mg") return "mg";
  if (t === "g") return "g";
  if (t === "iu" || t === "ky") return "IU"; // ky = kansainvälinen yksikkö
  return u.trim();
}

const TO_MG: Record<string, number> = { g: 1000, mg: 1, "µg": 0.001 };

/** Convert between g/mg/µg; vitamin D also from IU (1 µg = 40 IU). Null if impossible. */
export function convert(amount: number, from: string, to: string, key?: string): number | null {
  const f = normUnit(from);
  const t = normUnit(to);
  if (f === t) return amount;
  if (f === "IU" && key === "vitamin_d" && t === "µg") return amount / 40;
  if (f in TO_MG && t in TO_MG) return (amount * TO_MG[f]) / TO_MG[t];
  return null;
}

const slug = (s: string) =>
  norm(s)
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_|_$/g, "");

/** ASCII unit for keys/columns: µg → "ug". */
function unitSlug(u: string): string {
  return u === "µg" ? "ug" : slug(u) || "unit";
}

/**
 * Build a Micro from a name, amount and unit. Known nutrients get their
 * catalogue key/unit (converting the amount); unknown ones become custom
 * entries keyed by name + unit. Null if a known nutrient's unit can't be
 * converted (e.g. vitamin A in IU) or the amount is invalid.
 */
export function makeMicro(name: string, amount: number, unit: string): Micro | null {
  if (!(amount >= 0) || !Number.isFinite(amount) || name.trim() === "") return null;
  const def = findMicroDef(name);
  if (def) {
    const v = convert(amount, unit || def.unit, def.unit, def.key);
    return v === null ? null : { key: def.key, name: def.name, unit: def.unit, amount: v };
  }
  const u = normUnit(unit || "mg");
  const en = englishName(name);
  return { key: `x_${slug(en)}_${unitSlug(u)}`, name: en, unit: u, amount };
}
