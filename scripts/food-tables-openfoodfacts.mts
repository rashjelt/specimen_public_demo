/**
 * The Open Food Facts list (Food plan step 3, barcode, 2026-11-13):
 * `data/food-tables/openfoodfacts.csv` maps an Open Food Facts ingredient id
 * ("en:sugar") or category tag ("en:rolled-oats") to one table food, Fineli
 * first, then Matvaretabellen, then USDA where Fineli has none; by step 2b's
 * rule, where unsure no row. `skip` marks what is not a food (water,
 * flavouring, an additive class), `ferment` a culture. The list is
 * curated; `scripts/food-tables.mts` checks it with these functions and writes
 * it into FoodTables.sqlite (`openfoodfacts`). The app never matches by a
 * fuzzy name: an id without a row is named "Not matched".
 */

export const OFF_HEADER = ["Kind", "Open Food Facts ID", "Table", "ID", "Name"];

export type OffRow = { kind: string; id: string; table: string; code: string; name: string };

const KINDS = new Set(["ingredient", "category"]);
const TABLES = new Set(["fineli", "matvaretabellen", "usda"]);
/** A taxonomy id: a language, a colon, lower-case words joined by hyphens. */
const ID = /^[a-z]{2}:[a-z0-9]+(-[a-z0-9]+)*$/;

export function offRows(header: string[], rows: string[][]): OffRow[] {
  if (header.join(";") !== OFF_HEADER.join(";")) throw new Error(`openfoodfacts.csv: the header must be ${OFF_HEADER.join(";")}`);
  return rows.map((c) => ({ kind: c[0].trim(), id: c[1].trim(), table: c[2].trim(), code: c[3].trim(), name: c[4].trim() }));
}

/**
 * Every problem in the list: a bad kind or id, an id twice, a food that
 * doesn't exist or whose name isn't the one written beside it (so a wrong
 * ID fails), a category that isn't a food, a skip that names one.
 */
export function checkOffRows(rows: OffRow[], name: (table: string, code: string) => string | undefined): string[] {
  const errors: string[] = [];
  const seen = new Set<string>();
  for (const [n, r] of rows.entries()) {
    const at = `openfoodfacts.csv line ${n + 2} (${r.id})`;
    if (!KINDS.has(r.kind)) errors.push(`${at}: kind must be ingredient or category`);
    if (!ID.test(r.id)) errors.push(`${at}: not an Open Food Facts id`);
    const key = `${r.kind} ${r.id}`;
    if (seen.has(key)) errors.push(`${at}: listed twice`);
    seen.add(key);
    if (TABLES.has(r.table)) {
      const found = name(r.table, r.code);
      if (found === undefined) errors.push(`${at}: no such ${r.table} food ${r.code}`);
      else if (found !== r.name) errors.push(`${at}: ${r.table} ${r.code} is "${found}", not "${r.name}"`);
    } else if (r.table === "skip" || r.table === "ferment") {
      if (r.kind === "category") errors.push(`${at}: a category maps to a food`);
      if (r.code || r.name) errors.push(`${at}: a ${r.table} row names no food`);
    } else {
      errors.push(`${at}: table must be fineli, matvaretabellen, usda, skip or ferment`);
    }
  }
  return errors;
}
