/**
 * The food tables bundled in Specimen (Food plan step 2a, 2026-11-13), and the
 * crosswalk and the food profiles (step 2b).
 *
 * Reads the three tables in `data/food-tables/` (Fineli, Matvaretabellen,
 * USDA SR Legacy, as prepared in `docs/nutrition-data.md`: `;` separator,
 * UTF-8, values per 100 g, an empty cell = not analysed, never zero) and
 * writes `ios/HealthApp/FoodTables.sqlite`, the read-only file the app
 * searches. One SQLite table per CSV with its columns as named there, each
 * value as the CSV writes it (text, checked to be a number; half the size
 * of 8-byte reals), the empty cells as NULL, plus `search`: the names folded for the name search
 * (lower case, no accents, words split by spaces), the same fold as
 * `FoodTables.fold` in HealthCore. The nutrient rules are applied in the
 * app (HealthCore/FoodTables.swift), not here: the file is the tables as
 * published.
 *
 * Step 2b adds two tables from curated files this script checks:
 * - `crosswalk` from `data/food-tables/crosswalk.csv`: per Fineli food its
 *   state and the Matvaretabellen and USDA foods of the same food. A pair is
 *   linked unless its "not linked" cell gives a reason; a linked pair must
 *   be of the same state, not a USDA "enriched" food, and its kcal, fat,
 *   carbs and protein within 10 % or 2 g (20 kcal) of Fineli's. Only linked
 *   pairs go into the file; the others stay in the CSV for a later check.
 * - `profiles` from `data/food-profiles/<id>.json`: a Fineli food under a
 *   name from Fineli, its search words, any "take this nutrient from that
 *   table, because" line, and literature estimates for nutrients no linked
 *   table has. No table number: the app works the values out at the pick.
 * Every name beside an ID must be that ID's name, so a wrong ID fails.
 *
 * Step 3 (barcode) adds `openfoodfacts` from `data/food-tables/openfoodfacts.csv`
 * (kind, id, food_table, code): Open Food Facts ingredient ids and category
 * tags → a table food, skip or ferment (scripts/food-tables-openfoodfacts.mts).
 *
 *   node scripts/food-tables.mts          # check, then write the file
 *   node scripts/food-tables.mts --check  # check; fail if the file is out of date
 *
 * Generated, never edited by hand. `meta.source_sha256` is the hash of this
 * script, the three CSVs, the crosswalk, the profiles and the Open Food Facts list;
 * `scripts/food-tables.test.ts` checks it.
 */
import { createHash } from "node:crypto";
import { existsSync, readdirSync, readFileSync, renameSync, rmSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { DatabaseSync } from "node:sqlite";
import { findMicroDef, makeMicro } from "./micros.ts";
import { checkOffRows, offRows, type OffRow } from "./food-tables-openfoodfacts.mts";

// From the URL, not import.meta.dirname: the test imports this under Vitest.
const SELF = fileURLToPath(import.meta.url);
const ROOT = join(dirname(SELF), "..");
export const CSV_DIR = join(ROOT, "data/food-tables");
export const CROSSWALK = join(CSV_DIR, "crosswalk.csv");
export const OFF_LINKS = join(CSV_DIR, "openfoodfacts.csv");
const OFF_SCRIPT = join(dirname(SELF), "food-tables-openfoodfacts.mts");
export const PROFILE_DIR = join(ROOT, "data/food-profiles");
export const OUT = join(ROOT, "ios/HealthApp/FoodTables.sqlite");

/** Each table: its file, the ID column, the text columns (the rest are numbers), the names searched. */
export const TABLES = [
  { name: "fineli", file: "fineli_per100g.csv", id: "FOODID", text: ["FOODID", "Name FI", "Name EN"], names: ["Name FI", "Name EN"] },
  {
    name: "matvaretabellen",
    file: "matvaretabellen_per100g.csv",
    id: "FOODID",
    text: ["FOODID", "Name EN", "Food Group"],
    names: ["Name EN"],
  },
  { name: "usda", file: "usda_per100g.csv", id: "FDCID", text: ["FDCID", "NDB", "Name EN", "Category"], names: ["Name EN"] },
] as const;

export type TableName = (typeof TABLES)[number]["name"];

/** Lower case, accents off (ä → a), anything but letters and digits a space. */
export function fold(s: string): string {
  return s
    .normalize("NFD")
    .replace(/\p{M}/gu, "")
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, " ")
    .trim();
}

/** One CSV line with `"` quoting (`""` inside quotes is a quote). */
export function csvLine(line: string, sep = ";"): string[] {
  const out: string[] = [];
  let cell = "";
  let quoted = false;
  for (let i = 0; i < line.length; i++) {
    const c = line[i];
    if (quoted) {
      if (c === '"' && line[i + 1] === '"') {
        cell += '"';
        i++;
      } else if (c === '"') quoted = false;
      else cell += c;
    } else if (c === '"') quoted = true;
    else if (c === sep) {
      out.push(cell);
      cell = "";
    } else cell += c;
  }
  out.push(cell);
  return out;
}

export function csvRows(path: string): { header: string[]; rows: string[][] } {
  const lines = readFileSync(path, "utf8").replace(/^﻿/, "").split(/\r?\n/).filter((l) => l !== "");
  const header = csvLine(lines[0]);
  const rows = lines.slice(1).map((line, n) => {
    const cells = csvLine(line);
    if (cells.length !== header.length) throw new Error(`${path} line ${n + 2}: ${cells.length} cells, header ${header.length}`);
    return cells;
  });
  return { header, rows };
}

function profileFiles(): string[] {
  if (!existsSync(PROFILE_DIR)) return [];
  return readdirSync(PROFILE_DIR)
    .filter((f) => f.endsWith(".json"))
    .sort();
}

export function sourceHash(): string {
  const h = createHash("sha256");
  h.update(readFileSync(SELF));
  for (const t of TABLES) h.update(readFileSync(join(CSV_DIR, t.file)));
  if (existsSync(CROSSWALK)) h.update(readFileSync(CROSSWALK));
  h.update(readFileSync(OFF_SCRIPT));
  if (existsSync(OFF_LINKS)) h.update(readFileSync(OFF_LINKS));
  for (const f of profileFiles()) {
    h.update(f);
    h.update(readFileSync(join(PROFILE_DIR, f)));
  }
  return h.digest("hex");
}

const q = (name: string) => `"${name.replaceAll('"', '""')}"`;

// MARK: The crosswalk and the profiles

/** One food of a table: its cells by column, "" = not analysed. */
export type Food = Record<string, string>;
/** A table food by ID, or undefined for an unknown ID. */
export type Lookup = (table: TableName, id: string) => Food | undefined;

export const STATES = ["raw", "cooked", "dry", "as sold"] as const;
export type State = (typeof STATES)[number];

/** Words in a name that say its state (folded, whole words). "As sold" has none. */
const STATE_WORDS: Record<Exclude<State, "as sold">, string[]> = {
  raw: ["raw", "raaka"],
  cooked: [
    "cooked", "boiled", "baked", "roasted", "fried", "stewed", "steamed", "microwaved", "braised", "grilled", "broiled",
    "poached", "keitetty", "paistettu", "kypsennetty", "haudutettu", "uunissa", "grillattu", "hoyrytetty",
  ],
  // Uncooked rice or pasta is dry.
  dry: ["dry", "dried", "uncooked", "kuiva", "kuivattu"],
};

/** The states a name says it is in (none for most foods as sold). */
export function statesIn(name: string): Set<State> {
  const words = new Set(fold(name).split(" "));
  const out = new Set<State>();
  for (const [state, list] of Object.entries(STATE_WORDS) as [State, string[]][]) {
    if (list.some((w) => words.has(w))) out.add(state);
  }
  return out;
}

/** A name that says another state than the row's; "as sold" fits only a name that says none. */
export function stateConflict(state: State, name: string): string | null {
  const other = [...statesIn(name)].filter((s) => s !== state);
  return other.length ? `"${name}" is ${other.join(", ")}, the row says ${state}` : null;
}

/** USDA's "enriched" grain foods: US fortification, not Nordic food. */
export const enriched = (name: string) => fold(name).split(" ").includes("enriched");

/** HealthCore's `FoodTables.labelDiffers`, copied: the test holds the two equal. */
export const LABEL_DIFFERS = { share: 0.1, kcal: 20, grams: 2 };

const MACROS: [string, string, number][] = [
  ["Energy kcal", "kcal", LABEL_DIFFERS.kcal],
  ["Total Fat g", "fat", LABEL_DIFFERS.grams],
  ["Carbohydrates g", "carbs", LABEL_DIFFERS.grams],
  ["Protein g", "protein", LABEL_DIFFERS.grams],
];

/** kcal, fat, carbs or protein from Fineli's by more than `LABEL_DIFFERS`: step 2a's rule. */
export function macroConflict(fineli: Food, other: Food): string | null {
  const parts: string[] = [];
  for (const [col, word, abs] of MACROS) {
    if (!fineli[col] || !other[col]) continue;
    const a = Number(fineli[col]);
    const b = Number(other[col]);
    const d = Math.abs(a - b);
    if (d > LABEL_DIFFERS.share * a && d > abs) parts.push(`${word} ${b} against Fineli's ${a}`);
  }
  return parts.length ? parts.join(", ") : null;
}

export type CrosswalkRow = {
  fineli: string;
  fineliName: string;
  state: string;
  matvaretabellen: string;
  matvaretabellenName: string;
  matvaretabellenNotLinked: string;
  usda: string;
  usdaName: string;
  usdaNotLinked: string;
};

export const CROSSWALK_HEADER = [
  "Fineli ID",
  "Fineli name",
  "State",
  "Matvaretabellen ID",
  "Matvaretabellen name",
  "Matvaretabellen not linked",
  "USDA ID",
  "USDA name",
  "USDA not linked",
];

export function readCrosswalk(path = CROSSWALK): CrosswalkRow[] {
  if (!existsSync(path)) return [];
  const { header, rows } = csvRows(path);
  if (header.join(";") !== CROSSWALK_HEADER.join(";")) throw new Error(`crosswalk.csv: the header must be ${CROSSWALK_HEADER.join(";")}`);
  return rows.map((c) => ({
    fineli: c[0].trim(),
    fineliName: c[1].trim(),
    state: c[2].trim(),
    matvaretabellen: c[3].trim(),
    matvaretabellenName: c[4].trim(),
    matvaretabellenNotLinked: c[5].trim(),
    usda: c[6].trim(),
    usdaName: c[7].trim(),
    usdaNotLinked: c[8].trim(),
  }));
}

/** The linked pairs of one row (Fineli ID → each table's ID), or the reasons it fails. */
export function checkCrosswalkRow(row: CrosswalkRow, food: Lookup): { links: { matvaretabellen?: string; usda?: string }; errors: string[] } {
  const errors: string[] = [];
  const links: { matvaretabellen?: string; usda?: string } = {};
  const at = `crosswalk.csv, Fineli ${row.fineli}`;
  const fineli = food("fineli", row.fineli);
  if (!fineli) return { links, errors: [`${at}: no such Fineli food`] };
  if (row.fineliName !== fineli["Name EN"]) errors.push(`${at}: the name is "${fineli["Name EN"]}", not "${row.fineliName}"`);
  if (!(STATES as readonly string[]).includes(row.state)) {
    errors.push(`${at}: state "${row.state}" is not one of ${STATES.join(", ")}`);
    return { links, errors };
  }
  const state = row.state as State;
  const fineliState = stateConflict(state, `${fineli["Name FI"]} ${fineli["Name EN"]}`);
  if (fineliState) errors.push(`${at}: ${fineliState}`);
  const pairs: [TableName & ("matvaretabellen" | "usda"), string, string, string][] = [
    ["matvaretabellen", row.matvaretabellen, row.matvaretabellenName, row.matvaretabellenNotLinked],
    ["usda", row.usda, row.usdaName, row.usdaNotLinked],
  ];
  for (const [table, id, name, notLinked] of pairs) {
    if (!id) {
      if (name || notLinked) errors.push(`${at}: a ${table} name or reason without an ID`);
      continue;
    }
    const other = food(table, id);
    if (!other) {
      errors.push(`${at}: no ${table} food ${id}`);
      continue;
    }
    if (name !== other["Name EN"]) errors.push(`${at}: ${table} ${id} is "${other["Name EN"]}", not "${name}"`);
    if (notLinked) continue;
    const problems = [
      table === "usda" && enriched(other["Name EN"]) ? `USDA ${id} is an "enriched" food` : null,
      stateConflict(state, other["Name EN"]),
      macroConflict(fineli, other),
    ].filter((p): p is string => p !== null);
    for (const p of problems) errors.push(`${at} → ${table} ${id}: ${p}; not linked, so give the reason in "${table === "usda" ? "USDA" : "Matvaretabellen"} not linked"`);
    if (problems.length === 0) links[table] = id;
  }
  return { links, errors };
}

export type Estimate = { nutrient: string; amount: number; unit: string; study: string };
export type Prefer = { nutrient: string; table: TableName; because: string };
export type Profile = {
  fineli: string;
  name: { fi: string; en: string };
  search: string[];
  prefer?: Prefer[];
  estimates?: Estimate[];
};

const words = (s: string) => new Set(fold(s).split(" ").filter(Boolean));
const columnNutrient = (column: string) => column.slice(0, column.lastIndexOf(" "));
const columnUnit = (column: string) => column.slice(column.lastIndexOf(" ") + 1);

/** The catalogue key of a table column with a value ("Iron mg" → iron), by the catalogue in scripts/micros.ts. */
function columnKey(column: string): string | null {
  if (!column.includes(" ")) return null;
  return makeMicro(columnNutrient(column), 1, columnUnit(column))?.key ?? null;
}

/** A profile's problems: its Fineli food, its names from Fineli, its lines on the linked foods. */
export function checkProfile(
  id: string,
  p: Profile,
  food: Lookup,
  links: Map<string, { matvaretabellen?: string; usda?: string }>,
): string[] {
  const at = `food-profiles/${id}.json`;
  const errors: string[] = [];
  if (!/^[a-z0-9]+(-[a-z0-9]+)*$/.test(id)) errors.push(`${at}: the file name is lower case words joined by "-"`);
  const known = new Set(["fineli", "name", "search", "prefer", "estimates"]);
  for (const k of Object.keys(p)) if (!known.has(k)) errors.push(`${at}: unknown field "${k}"`);
  const fineli = typeof p.fineli === "string" ? food("fineli", p.fineli) : undefined;
  if (!fineli) return [...errors, `${at}: no such Fineli food ${p.fineli}`];
  if (!p.name?.fi || !p.name?.en) return [...errors, `${at}: a name in Finnish and English`];
  for (const [lang, col] of [["fi", "Name FI"], ["en", "Name EN"]] as const) {
    const from = words(fineli[col]);
    const extra = [...words(p.name[lang])].filter((w) => !from.has(w));
    if (extra.length) errors.push(`${at}: name.${lang} "${p.name[lang]}" has words Fineli ${p.fineli} hasn't (${extra.join(", ")})`);
  }
  if (!Array.isArray(p.search) || p.search.some((s) => typeof s !== "string" || fold(s) === "")) errors.push(`${at}: search is a list of words`);
  const link = links.get(p.fineli);
  if (!link) errors.push(`${at}: Fineli ${p.fineli} has no row in crosswalk.csv`);
  const linked: [TableName, Food][] = [["fineli", fineli]];
  for (const t of ["matvaretabellen", "usda"] as const) {
    const code = link?.[t];
    const f = code ? food(t, code) : undefined;
    if (f) linked.push([t, f]);
  }
  for (const pr of p.prefer ?? []) {
    const f = linked.find(([t]) => t === pr.table)?.[1];
    if (!pr.because?.trim()) errors.push(`${at}: prefer ${pr.nutrient}: say why ("because")`);
    if (!f) errors.push(`${at}: prefer ${pr.nutrient} from ${pr.table}: no linked ${pr.table} food`);
    else if (!f[pr.nutrient]) errors.push(`${at}: prefer ${pr.nutrient} from ${pr.table}: that food has no value for it`);
    if (!findMicroDef(columnNutrient(pr.nutrient))) errors.push(`${at}: prefer ${pr.nutrient}: not a nutrient column`);
  }
  const has = new Map<string, string>();
  for (const [t, f] of linked) {
    for (const [col, v] of Object.entries(f)) {
      const key = v !== "" && Number.isFinite(Number(v)) ? columnKey(col) : null;
      if (key && !has.has(key)) has.set(key, `${t} has ${col}`);
    }
  }
  for (const e of p.estimates ?? []) {
    const m = typeof e.amount === "number" && e.amount > 0 ? makeMicro(e.nutrient, e.amount, e.unit) : null;
    if (!m) {
      errors.push(`${at}: estimate ${e.nutrient}: a name, an amount above 0 and a unit`);
      continue;
    }
    if (!e.study?.trim()) errors.push(`${at}: estimate ${e.nutrient}: name its study`);
    const taken = has.get(m.key);
    if (taken) errors.push(`${at}: estimate ${e.nutrient}: a linked table has it (${taken})`);
  }
  return errors;
}

/** Every check over the crosswalk and the profiles; throws with all problems found. */
export function checkAll(food: Lookup, rows = readCrosswalk(), files = profileFiles(), off = readOffLinks()) {
  const errors: string[] = [];
  errors.push(...checkOffRows(off, (table, code) => food(table as TableName, code)?.["Name EN"]));
  const links = new Map<string, { matvaretabellen?: string; usda?: string }>();
  for (const row of rows) {
    if (links.has(row.fineli)) errors.push(`crosswalk.csv: Fineli ${row.fineli} twice`);
    const r = checkCrosswalkRow(row, food);
    errors.push(...r.errors);
    links.set(row.fineli, r.links);
  }
  const profiles: { id: string; p: Profile }[] = [];
  const byFineli = new Map<string, string>();
  for (const f of files) {
    const id = f.replace(/\.json$/, "");
    let p: Profile;
    try {
      p = JSON.parse(readFileSync(join(PROFILE_DIR, f), "utf8"));
    } catch (e) {
      errors.push(`food-profiles/${f}: ${(e as Error).message}`);
      continue;
    }
    const other = byFineli.get(p.fineli);
    if (other) errors.push(`food-profiles/${f}: Fineli ${p.fineli} has a profile already (${other})`);
    byFineli.set(p.fineli, id);
    errors.push(...checkProfile(id, p, food, links));
    profiles.push({ id, p });
  }
  if (errors.length) throw new Error(`The crosswalk, a profile or the Open Food Facts list fails:\n${errors.join("\n")}`);
  return { links, profiles, off };
}

export function readOffLinks(path = OFF_LINKS): OffRow[] {
  if (!existsSync(path)) return [];
  const { header, rows } = csvRows(path);
  return offRows(header, rows);
}

// MARK: The file

type Read = { header: string[]; rows: string[][]; byId: Map<string, string[]> };

function readTables(): Map<TableName, Read> {
  const out = new Map<TableName, Read>();
  for (const t of TABLES) {
    const { header, rows } = csvRows(join(CSV_DIR, t.file));
    const idAt = header.indexOf(t.id);
    out.set(t.name, { header, rows, byId: new Map(rows.map((r) => [r[idAt], r])) });
  }
  return out;
}

function lookup(tables: Map<TableName, Read>): Lookup {
  return (table, id) => {
    const t = tables.get(table)!;
    const r = t.byId.get(id);
    return r ? Object.fromEntries(t.header.map((h, i) => [h, r[i]])) : undefined;
  };
}

function build(path: string, tables: Map<TableName, Read>) {
  const { links, profiles, off } = checkAll(lookup(tables));
  if (existsSync(path)) rmSync(path);
  const db = new DatabaseSync(path);
  db.exec("PRAGMA journal_mode = DELETE; PRAGMA page_size = 4096;");
  db.exec("CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)");
  db.exec("BEGIN");
  for (const t of TABLES) {
    const { header, rows } = tables.get(t.name)!;
    const text = new Set<string>(t.text);
    const cols = header.map((h) => `${q(h)}${text.has(h) ? " TEXT" : ""}${h === t.id ? " PRIMARY KEY" : ""}`);
    db.exec(`CREATE TABLE ${t.name} (${cols.join(", ")}, search TEXT NOT NULL)`);
    const insert = db.prepare(
      `INSERT INTO ${t.name} (${header.map(q).join(", ")}, search) VALUES (${header.map(() => "?").join(", ")}, ?)`,
    );
    for (const [n, cells] of rows.entries()) {
      const values = cells.map((c, i) => {
        if (text.has(header[i])) return c;
        if (c.trim() === "") return null;
        const x = Number(c);
        if (!Number.isFinite(x)) throw new Error(`${t.file} line ${n + 2}, ${header[i]}: not a number: ${c}`);
        return c.trim();
      });
      const search = fold(t.names.map((name) => cells[header.indexOf(name)]).join(" "));
      insert.run(...values, search);
    }
  }
  // Only linked pairs; a Fineli food without one has no row.
  db.exec("CREATE TABLE crosswalk (fineli TEXT PRIMARY KEY, matvaretabellen TEXT, usda TEXT)");
  const link = db.prepare("INSERT INTO crosswalk (fineli, matvaretabellen, usda) VALUES (?, ?, ?)");
  for (const [fineli, l] of [...links].sort(([a], [b]) => a.localeCompare(b))) {
    if (l.matvaretabellen || l.usda) link.run(fineli, l.matvaretabellen ?? null, l.usda ?? null);
  }
  // The study stays in the profile file; the app needs the nutrient, amount and unit.
  db.exec(
    "CREATE TABLE profiles (id TEXT PRIMARY KEY, name_fi TEXT NOT NULL, name_en TEXT NOT NULL, fineli TEXT NOT NULL UNIQUE, prefer TEXT NOT NULL, estimates TEXT NOT NULL, search TEXT NOT NULL)",
  );
  const profile = db.prepare("INSERT INTO profiles (id, name_fi, name_en, fineli, prefer, estimates, search) VALUES (?, ?, ?, ?, ?, ?, ?)");
  for (const { id, p } of profiles) {
    profile.run(
      id,
      p.name.fi,
      p.name.en,
      p.fineli,
      JSON.stringify(Object.fromEntries((p.prefer ?? []).map((x) => [x.nutrient, x.table]))),
      JSON.stringify((p.estimates ?? []).map(({ nutrient, amount, unit }) => ({ nutrient, amount, unit }))),
      fold([p.name.fi, p.name.en, ...p.search].join(" ")),
    );
  }
  db.exec("CREATE TABLE openfoodfacts (kind TEXT NOT NULL, id TEXT NOT NULL, food_table TEXT NOT NULL, code TEXT, PRIMARY KEY (kind, id))");
  const offLink = db.prepare("INSERT INTO openfoodfacts (kind, id, food_table, code) VALUES (?, ?, ?, ?)");
  for (const r of off) offLink.run(r.kind, r.id, r.table, r.code || null);
  db.prepare("INSERT INTO meta (key, value) VALUES (?, ?)").run("source_sha256", sourceHash());
  db.exec("COMMIT");
  db.exec("VACUUM");
  db.close();
}

export function builtHash(path = OUT): string | null {
  if (!existsSync(path)) return null;
  const db = new DatabaseSync(path, { readOnly: true });
  const row = db.prepare("SELECT value FROM meta WHERE key = 'source_sha256'").get() as { value: string } | undefined;
  db.close();
  return row?.value ?? null;
}

/** The crosswalk and profiles checked against the CSVs (the test runs this). */
export function checkFiles() {
  return checkAll(lookup(readTables()));
}

if (process.argv[1] && resolve(process.argv[1]) === SELF) {
  try {
    if (process.argv.includes("--check")) {
      const { links, profiles, off } = checkFiles();
      if (builtHash() !== sourceHash()) {
        console.error("ios/HealthApp/FoodTables.sqlite is out of date: run npm run food:tables");
        process.exit(1);
      }
      console.log(`FoodTables.sqlite is up to date (${profiles.length} profiles, ${links.size} crosswalk rows, ${off.length} Open Food Facts rows checked)`);
    } else {
      const tmp = `${OUT}.tmp`;
      build(tmp, readTables());
      renameSync(tmp, OUT);
      console.log(`Wrote ${OUT}`);
    }
  } catch (e) {
    console.error((e as Error).message);
    process.exit(1);
  }
}
