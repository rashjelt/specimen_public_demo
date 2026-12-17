/**
 * The server's rules for the phone's database (local-first plan step 3,
 * 17a): runs every migration in PGlite, reads the final schema's checks,
 * foreign keys, unique keys and the five triggers from the catalogue, and
 * writes `ios/Packages/HealthModules/Sources/HealthData/Mirror/MirrorRules.swift`,
 * which the step 3 migration (`MirrorMigrations.swift`) rebuilds the phone's
 * tables with.
 *
 * Run once, from the repo root: `node scripts/phone-rules.mts`. The file it
 * wrote is part of a registered migration, so it is never written again
 * (from step 3 on the phone's database is the only store and changes by
 * its own migrations); the script stays as the record of how it was made.
 *
 * - Checks: Postgres's text (`pg_get_constraintdef`) with its casts and
 *   `= ANY (ARRAY[…])` turned into SQLite; the ones with Postgres-only
 *   functions or operators, and every comparison of two timestamps (the
 *   phone keeps `+00:00` and `.000Z` text, so they're compared as times),
 *   translated by hand in HAND. Anything else Postgres-only stops the script.
 * - Column-type limits (numeric(6,1), smallint) aren't copied: a value stays
 *   exactly as entered.
 * - Foreign keys between the app's tables, deferred to the end of each
 *   write; those to auth.users aren't (the phone has no accounts table).
 */
import { writeFileSync } from "node:fs";
import { join } from "node:path";
import { migratedDb } from "../supabase/tests/pglite.ts";

const OUT = join(import.meta.dirname, "..", "ios/Packages/HealthModules/Sources/HealthData/Mirror/MirrorRules.swift");

/** Server-only tables: none of their rules reach the phone. */
const SERVER_ONLY = new Set(["oura_documents", "oura_tokens", "oura_oauth_states", "deleted_records", "sync_horizon"]);
/** The label history tables: new on the phone in step 3. */
const HISTORY = ["foods_history", "intake_products_history"];

/** Checks translated by hand, by constraint name. */
const HAND: Record<string, string> = {
  // IS DISTINCT FROM
  foods_alcohol_abv: "substance IS NOT 'alcohol' OR abv IS NOT NULL",
  // ~ '^[0-9]{8,14}$'
  foods_barcode_digits: "barcode IS NULL OR (length(barcode) BETWEEN 8 AND 14 AND barcode NOT GLOB '*[^0-9]*')",
  // jsonb_typeof, jsonb_array_length
  foods_recipe_list: "recipe IS NULL OR (json_type(recipe) = 'array' AND json_array_length(recipe) <= 100)",
  // num_nonnulls
  intake_routine_items_check: "(product_id IS NOT NULL) + (food_id IS NOT NULL) = 1",
  intake_routine_schedules_check: "(product_id IS NOT NULL) + (food_id IS NOT NULL) = 1",
  intake_routine_skips_check: "(product_id IS NOT NULL) + (food_id IS NOT NULL) <= 1",
  // EXTRACT(isodow …) = 1: a Monday
  photo_settings_cycle_start_check: "cycle_start IS NULL OR strftime('%w', cycle_start) = '1'",
  // ~ '^[0-2][0-9]:[0-5][0-9]$'
  photo_settings_reminder_time_check: "reminder_time GLOB '[0-2][0-9]:[0-5][0-9]'",
  // ~ '^#[0-9a-f]{6}$'
  profile_accent_color_check: "accent_color GLOB '#[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]'",
  // Timestamps compared as times.
  nights_check1: "ended_at IS NULL OR julianday(ended_at) >= julianday(started_at)",
  nights_check2: "end_at IS NULL OR julianday(end_at) >= julianday(started_at)",
  sleep_segments_check: "julianday(end_at) > julianday(start_at)",
};

const db = await migratedDb();

type Col = { table: string; name: string; type: string; notNull: boolean };
const columns = (
  await db.query<Col>(`
    select c.relname as table, a.attname as name, format_type(a.atttypid, a.atttypmod) as type, a.attnotnull as "notNull"
    from pg_attribute a join pg_class c on c.oid = a.attrelid join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r' and a.attnum > 0 and not a.attisdropped
    order by c.relname, a.attnum`)
).rows;
const tableNames = [...new Set(columns.map((c) => c.table))].filter((t) => !SERVER_ONLY.has(t)).sort();
const colsOf = (t: string) => columns.filter((c) => c.table === t);
const isTime = (t: string, name: string) => colsOf(t).some((c) => c.name === name && c.type.startsWith("timestamp"));

type Con = { table: string; name: string; type: string; def: string; ref: string | null; cols: string[]; refCols: string[]; del: string };
const constraints = (
  await db.query<Con>(`
    select c.relname as table, con.conname as name, con.contype as type, pg_get_constraintdef(con.oid) as def,
      (select r.relname from pg_class r join pg_namespace rn on rn.oid = r.relnamespace
        where r.oid = con.confrelid and rn.nspname = 'public') as ref,
      (select array_agg(a.attname order by k.ord) from unnest(con.conkey) with ordinality k(n, ord)
        join pg_attribute a on a.attrelid = con.conrelid and a.attnum = k.n) as cols,
      (select array_agg(a.attname order by k.ord) from unnest(con.confkey) with ordinality k(n, ord)
        join pg_attribute a on a.attrelid = con.confrelid and a.attnum = k.n) as "refCols",
      con.confdeltype as del
    from pg_constraint con join pg_class c on c.oid = con.conrelid join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and con.contype in ('c', 'f', 'u')
    order by c.relname, con.conname`)
).rows.filter((c) => !SERVER_ONLY.has(c.table));

/** Unique indexes that no constraint makes (the source-and-time keys). */
const uniqueIndexes = (
  await db.query<{ table: string; name: string; cols: string[] }>(`
    select t.relname as table, i.relname as name,
      (select array_agg(a.attname order by k.ord) from unnest(x.indkey) with ordinality k(n, ord)
        join pg_attribute a on a.attrelid = x.indrelid and a.attnum = k.n) as cols
    from pg_index x join pg_class i on i.oid = x.indexrelid join pg_class t on t.oid = x.indrelid
    join pg_namespace n on n.oid = t.relnamespace
    where n.nspname = 'public' and x.indisunique and not x.indisprimary
      and not exists (select 1 from pg_constraint con where con.conindid = x.indexrelid)
    order by t.relname, i.relname`)
).rows.filter((u) => !SERVER_ONLY.has(u.table));

function translate(c: Con): string {
  if (HAND[c.name]) return HAND[c.name];
  let s = c.def.replace(/^CHECK \((.*)\)$/s, "$1");
  s = s.replace(/'((?:[^']|'')*)'::text/g, "'$1'");
  s = s.replace(/\((-?\d+(?:\.\d+)?)\)::numeric/g, "$1");
  s = s.replace(/'(-?\d+)'::integer/g, "$1");
  s = s.replace(/\((\w+)\)::integer/g, "$1");
  s = s.replace(/\((-?\d+(?:\.\d+)?)\)::double precision/g, "$1");
  s = s.replace(/(\w+) = ANY \(ARRAY\[([^\]]*)\]\)/g, "$1 IN ($2)");
  s = s.replace(/\bchar_length\(/g, "length(");
  for (const bad of ["::", "~", "ANY", "ARRAY", "jsonb", "num_nonnulls", "EXTRACT", "DISTINCT"]) {
    if (s.includes(bad)) throw new Error(`${c.table}.${c.name}: "${bad}" left in ${s}; translate it in HAND`);
  }
  for (const m of s.matchAll(/\b(\w+)\s*(>=|<=|>|<)\s*(\w+)\b/g)) {
    if (isTime(c.table, m[1]) || isTime(c.table, m[3])) throw new Error(`${c.table}.${c.name} compares a timestamp: add it to HAND`);
  }
  return s;
}

const ACTION: Record<string, string> = { c: " ON DELETE CASCADE", n: " ON DELETE SET NULL", a: "", r: "" };
const q = (s: string) => `"${s}"`;

type Rules = { checks: string[]; foreignKeys: string[]; unique: string[] };
const rules = new Map<string, Rules>(tableNames.map((t) => [t, { checks: [], foreignKeys: [], unique: [] }]));
let handCount = 0;
for (const c of constraints) {
  const r = rules.get(c.table)!;
  if (c.type === "c") {
    if (HAND[c.name]) handCount++;
    r.checks.push(translate(c));
  } else if (c.type === "f") {
    if (!c.ref) continue; // auth.users
    if (!(c.del in ACTION)) throw new Error(`${c.table}.${c.name}: delete action ${c.del}`);
    r.foreignKeys.push(
      `FOREIGN KEY (${c.cols.map(q).join(", ")}) REFERENCES ${q(c.ref)} (${c.refCols.map(q).join(", ")})${ACTION[c.del]} DEFERRABLE INITIALLY DEFERRED`,
    );
  } else {
    r.unique.push(`CREATE UNIQUE INDEX ${q(c.name)} ON ${q(c.table)} (${c.cols.map(q).join(", ")})`);
  }
}
for (const u of uniqueIndexes) rules.get(u.table)!.unique.push(`CREATE UNIQUE INDEX ${q(u.name)} ON ${q(u.table)} (${u.cols.map(q).join(", ")})`);
if (handCount !== Object.keys(HAND).length) throw new Error(`HAND names a check that isn't there (${handCount} of ${Object.keys(HAND).length})`);

// The history tables, as the phone's mirror keeps tables (MirrorTable's kinds).
function sqliteType(pg: string): string {
  if (pg.endsWith("[]") || pg === "jsonb" || pg === "json") return "TEXT";
  if (["smallint", "integer", "bigint", "boolean"].includes(pg)) return "INTEGER";
  if (pg === "real" || pg === "double precision" || pg.startsWith("numeric")) return "REAL";
  return "TEXT";
}
const historyTables = HISTORY.map((t) => {
  const cols = colsOf(t).map((c) => `${q(c.name)} ${sqliteType(c.type)}${c.notNull ? " NOT NULL" : ""}`);
  return `CREATE TABLE ${q(t)} (${cols.join(", ")}, PRIMARY KEY ("id"))`;
});

// The five triggers, as the server's functions do them (their text in the
// migrations; `select pg_get_functiondef(…)` shows the final ones).
const NOW = "strftime('%Y-%m-%dT%H:%M:%fZ', 'now')";
const UUID =
  "lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || substr(hex(randomblob(2)), 2) || '-' || " +
  "substr('89ab', 1 + (abs(random()) % 4), 1) || substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6)))";

/** to_jsonb(row) - 'change_xid': booleans and json as JSON, the rest as stored. */
function rowJSON(t: string, row: "OLD" | "NEW"): string {
  const parts = colsOf(t)
    .filter((c) => c.name !== "change_xid")
    .map((c) => {
      const v = `${row}.${q(c.name)}`;
      if (c.type === "boolean") return `'${c.name}', json(CASE WHEN ${v} IS NULL THEN NULL WHEN ${v} THEN 'true' ELSE 'false' END)`;
      if (c.type === "jsonb" || c.type === "json" || c.type.endsWith("[]")) return `'${c.name}', json(${v})`;
      return `'${c.name}', ${v}`;
    });
  return `json_object(${parts.join(", ")})`;
}

function changed(t: string, skip: string[]): string {
  return colsOf(t)
    .filter((c) => !skip.includes(c.name))
    .map((c) => (c.type === "jsonb" || c.type === "json" ? `json(OLD.${q(c.name)}) IS NOT json(NEW.${q(c.name)})` : `OLD.${q(c.name)} IS NOT NEW.${q(c.name)}`))
    .join(" OR ");
}

const VERSION_SKIP = ["default_grams", "archived", "deleted_at", "position", "updated_at", "change_xid", "affects_sleep_hours", "in_insights", "half_life_hours", "sleep_effect"];
const triggers: string[] = [];
for (const [table, history, key] of [["foods", "foods_history", "food_id"], ["intake_products", "intake_products_history", "product_id"]]) {
  // stamp_deleted_at (BEFORE UPDATE OF archived on the server; SQLite can't set NEW, so after, on the row).
  triggers.push(
    `CREATE TRIGGER ${table}_deleted_at AFTER UPDATE OF archived ON ${q(table)} WHEN NEW.archived IS NOT OLD.archived BEGIN ` +
      `UPDATE ${q(table)} SET deleted_at = CASE WHEN NEW.archived THEN ${NOW} ELSE NULL END WHERE id = NEW.id; END`,
  );
  // keep_version
  triggers.push(
    `CREATE TRIGGER ${history} AFTER UPDATE ON ${q(table)} WHEN ${changed(table, VERSION_SKIP)} BEGIN ` +
      `INSERT INTO ${q(history)} (id, user_id, ${key}, replaced_at, data) VALUES (${UUID}, OLD.user_id, OLD.id, ${NOW}, ${rowJSON(table, "OLD")}); END`,
  );
  // keep_skip_names
  triggers.push(
    `CREATE TRIGGER ${table}_keep_skip_names BEFORE DELETE ON ${q(table)} BEGIN ` +
      `UPDATE intake_routine_skips SET name = OLD.name WHERE ${table === "foods" ? "food_id" : "product_id"} = OLD.id; END`,
  );
}
for (const table of ["profile", "nutrition_targets"]) {
  // keep_history: every insert, and every update that changed more than its stamps.
  const insert = `INSERT INTO ${q(table + "_history")} (id, user_id, changed_at, data, updated_at, change_xid) VALUES (${UUID}, NEW.user_id, ${NOW}, ${rowJSON(table, "NEW")}, ${NOW}, 0);`;
  triggers.push(`CREATE TRIGGER ${table}_history_insert AFTER INSERT ON ${q(table)} BEGIN ${insert} END`);
  triggers.push(`CREATE TRIGGER ${table}_history_update AFTER UPDATE ON ${q(table)} WHEN ${changed(table, ["updated_at", "change_xid"])} BEGIN ${insert} END`);
}
// freeze_session_exercises: before a template's exercises change, each
// workout following it keeps the list as it was (ties by id, as the phone did).
for (const [op, row] of [["INSERT", "NEW"], ["UPDATE", "NEW"], ["DELETE", "OLD"]]) {
  triggers.push(
    `CREATE TRIGGER template_exercises_freeze_${op.toLowerCase()} BEFORE ${op} ON "template_exercises" BEGIN ` +
      `UPDATE workout_sessions SET exercise_ids = (SELECT json_group_array(exercise_id) FROM (SELECT exercise_id FROM template_exercises ` +
      `WHERE template_id = ${row}.template_id ORDER BY position, id)) WHERE template_id = ${row}.template_id AND exercise_ids IS NULL; END`,
  );
}

await db.close();

const lit = (s: string) => `#"${s}"#`;
const list = (xs: string[], indent: string) => (xs.length ? `[\n${xs.map((x) => `${indent}  ${lit(x)},`).join("\n")}\n${indent}]` : "[]");
const body = tableNames
  .filter((t) => !HISTORY.includes(t))
  .map((t) => {
    const r = rules.get(t)!;
    return `    Rules(\n      table: ${JSON.stringify(t)},\n      checks: ${list(r.checks, "      ")},\n      foreignKeys: ${list(r.foreignKeys, "      ")},\n      unique: ${list(r.unique, "      ")}\n    ),`;
  })
  .join("\n");

const counts = [...rules.values()].reduce((a, r) => [a[0] + r.checks.length, a[1] + r.foreignKeys.length, a[2] + r.unique.length], [0, 0, 0]);
const swift = `// Made once by scripts/phone-rules.mts on 2026-11-22 from the server's final
// schema (local-first plan step 3): ${counts[0]} checks (${handCount} translated by hand), ${counts[1]} foreign keys,
// ${counts[2]} unique keys, the label history tables and the five triggers. Part of a
// registered migration: never edited, never made again.

enum MirrorRules {
  struct Rules: Sendable {
    let table: String
    let checks: [String]
    let foreignKeys: [String]
    let unique: [String]
  }

  static let tables: [Rules] = [
${body}
  ]

  /// foods_history and intake_products_history, as on the server.
  static let historyTables: [String] = ${list(historyTables, "  ")}

  /// stamp_deleted_at, keep_version, keep_skip_names (foods, intake_products),
  /// keep_history (profile, nutrition_targets), freeze_session_exercises.
  static let triggers: [String] = ${list(triggers, "  ")}
}
`;
writeFileSync(OUT, swift);
console.log(`Wrote ${OUT}: ${counts[0]} checks (${handCount} by hand), ${counts[1]} foreign keys, ${counts[2]} unique keys, ${triggers.length} triggers`);
