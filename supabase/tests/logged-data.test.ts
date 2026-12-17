/**
 * What you log is kept as logged (batch E, 2026-11-11): earlier versions of
 * a food or an intake product, past logs left alone on request, the phone's
 * logged moment, skips that outlive their product, RIR and the wider
 * decimals; a mixed food's recipe (Food plan step 2c). Same PGlite stand-in as functions.test.ts.
 */
import { beforeAll, describe, expect, it } from "vitest";
import { migratedDb, migration, type Db } from "./pglite";

let db: Db;

beforeAll(async () => {
  db = await migratedDb();
}, 60_000);

async function signedIn(): Promise<string> {
  await db.asAdmin();
  const id = await db.user();
  await db.as(id);
  return id;
}

async function rows<T = Record<string, unknown>>(sql: string, params: unknown[] = []): Promise<T[]> {
  return (await db.query<T>(sql, params)).rows;
}

async function one<T = Record<string, unknown>>(sql: string, params: unknown[] = []): Promise<T> {
  return (await rows<T>(sql, params))[0];
}

async function food(name = "Oats"): Promise<string> {
  return (await one<{ id: string }>("insert into foods (name, kcal_100g, protein_100g, carbs_100g, fat_100g) values ($1, 380, 13, 60, 7) returning id", [name])).id;
}

describe("past logs and earlier versions (E1)", () => {
  it("save_food with p_fix_past false leaves past logs as logged, also when their amount is edited; each version is kept", async () => {
    await signedIn();
    const oats = await food();
    const entry = (
      await one<{ id: string }>("select log_food_entry('2026-11-01', 'Breakfast', null, null, $1) as id", [
        JSON.stringify([{ food_id: oats, grams: 80 }]),
      ])
    ).id;
    // Logging moves default_grams: not a new version.
    expect(await rows("select * from foods_history")).toHaveLength(0);

    await db.query("select save_food($1, $2, false, null, false)", [oats, JSON.stringify({ name: "Oats (new recipe)", kcal_100g: 390 })]);
    const past = () => one<{ name: string; kcal: number }>("select name, kcal_100g::float as kcal from food_entry_items where entry_id = $1", [entry]);
    expect(await past()).toEqual({ name: "Oats", kcal: 380 });
    await db.query("select update_food_entry($1, 'Breakfast', $2)", [entry, JSON.stringify([{ food_id: oats, grams: 90 }])]);
    expect(await past()).toEqual({ name: "Oats", kcal: 380 });
    const later = (
      await one<{ id: string }>("select log_food_entry('2026-11-02', 'Breakfast', null, null, $1) as id", [
        JSON.stringify([{ food_id: oats, grams: 80 }]),
      ])
    ).id;
    expect(await one("select kcal_100g::float as kcal from food_entry_items where entry_id = $1", [later])).toEqual({ kcal: 390 });

    // Fixed the default way (the web's): every log takes it.
    await db.query("select save_food($1, $2)", [oats, JSON.stringify({ kcal_100g: 395 })]);
    expect(await rows("select kcal_100g::float as kcal from food_entry_items")).toEqual([{ kcal: 395 }, { kcal: 395 }]);

    expect(
      await rows("select food_id, data->>'name' as name, (data->>'kcal_100g')::float as kcal, data ? 'change_xid' as x from foods_history order by replaced_at, data->>'updated_at'"),
    ).toEqual([
      { food_id: oats, name: "Oats", kcal: 380, x: false },
      { food_id: oats, name: "Oats (new recipe)", kcal: 390, x: false },
    ]);
    // Kept as written: no changing or removing a version.
    await db.query("update foods_history set data = '{}'");
    await db.query("delete from foods_history");
    expect(await rows("select * from foods_history")).toHaveLength(2);
    await signedIn();
    expect(await rows("select * from foods_history")).toHaveLength(0);
  });

  it("save_intake_product with p_fix_past false keeps past logs' strength; the old product is kept", async () => {
    await signedIn();
    const id = "77777777-7777-4777-8777-777777777777";
    const save = (strength: number, fix: boolean | null) =>
      db.query("select save_intake_product($1, 'supplement', 'Vitamin D', 'dose', 1, '[]', $2, 'µg', coalesce($3, true))", [id, strength, fix]);
    await save(25, null);
    await db.query(
      "insert into intake_entries (substance, product_id, name, unit, dose, strength, strength_unit, taken_at) values ('supplement', $1, 'Vitamin D', 'dose', 1, 25, 'µg', now())",
      [id],
    );
    await save(50, false);
    expect(await rows("select strength::float from intake_entries")).toEqual([{ strength: 25 }]);
    await save(75, true);
    expect(await rows("select strength::float from intake_entries")).toEqual([{ strength: 75 }]);
    expect(await rows("select (data->>'strength')::float as s from intake_products_history where product_id = $1 order by replaced_at, data->>'updated_at'", [id])).toEqual([
      { s: 25 },
      { s: 50 },
    ]);
    // Archiving or moving it isn't a new version.
    await db.query("update intake_products set archived = true, position = 3");
    expect(await rows("select * from intake_products_history")).toHaveLength(2);
  });
});

describe("the phone's logged moment (E2)", () => {
  it("log_food_entry keeps p_created_at, and is now() without it (the web)", async () => {
    await signedIn();
    const oats = await food();
    const items = JSON.stringify([{ food_id: oats, grams: 80 }]);
    const sent = await one<{ id: string }>(
      "select log_food_entry('2026-11-01', 'Breakfast', null, null, $1, null, null, '2026-11-01T06:05:00Z') as id",
      [items],
    );
    expect(await one("select created_at = '2026-11-01T06:05:00Z' as same from food_entries where id = $1", [sent.id])).toEqual({
      same: true,
    });
    const web = await one<{ id: string }>("select log_food_entry('2026-11-01', 'Lunch', null, null, $1) as id", [items]);
    expect(await one("select created_at > now() - interval '1 minute' as now from food_entries where id = $1", [web.id])).toEqual({ now: true });
  });

  it("the rows the phone inserts keep the created_at it sends", async () => {
    await signedIn();
    await db.query(
      "insert into intake_entries (substance, name, unit, dose, taken_at, created_at) values ('nicotine', 'Pouch', 'pouch', 1, now(), '2026-11-01T22:00:00Z')",
    );
    await db.query("insert into body_weights (kg, measured_at, source, created_at) values (80, now(), 'manual', '2026-11-01T07:00:00Z')");
    expect(
      await rows("select created_at = '2026-11-01T22:00:00Z' as same from intake_entries union all select created_at = '2026-11-01T07:00:00Z' from body_weights"),
    ).toEqual([{ same: true }, { same: true }]);
  });
});

describe("skips outlive their item (E5)", () => {
  it("a purged supplement's skips stay, with its name; a skip still has at most one item", async () => {
    const me = await signedIn();
    const product = "88888888-8888-4888-8888-888888888888";
    await db.query("select save_intake_product($1, 'supplement', 'Vitamin D', 'dose', 1, '[]', 25, 'µg')", [product]);
    const oil = (await one<{ id: string }>("insert into foods (name, kcal_100g, protein_100g, carbs_100g, fat_100g, substance) values ('Fish oil', 900, 0, 0, 100, 'supplement') returning id")).id;
    await db.query("insert into intake_routine_skips (routine, product_id, day) values ('am', $1, '2026-11-01')", [product]);
    await db.query("insert into intake_routine_skips (routine, food_id, day) values ('pm', $1, '2026-11-01')", [oil]);
    await expect(
      db.query("insert into intake_routine_skips (routine, product_id, food_id, day) values ('am', $1, $2, '2026-11-02')", [product, oil]),
    ).rejects.toThrow("intake_routine_skips_check");
    await db.query("update intake_products set archived = true");
    await db.query("update foods set archived = true where id = $1", [oil]);

    await db.asAdmin();
    await db.query("update intake_products set deleted_at = now() - interval '91 days' where id = $1", [product]);
    await db.query("update foods set deleted_at = now() - interval '91 days' where id = $1", [oil]);
    await db.query("select purge_deleted_substances($1)", [me]);
    await db.as(me);
    expect(await rows("select * from intake_products")).toHaveLength(0);
    expect(await rows("select routine, product_id, food_id, name, day::text from intake_routine_skips order by routine")).toEqual([
      { routine: "am", product_id: null, food_id: null, name: "Vitamin D", day: "2026-11-01" },
      { routine: "pm", product_id: null, food_id: null, name: "Fish oil", day: "2026-11-01" },
    ]);
  });
});

describe("room for what is logged (E4)", () => {
  it("RIR 5 is accepted and 6 refused", async () => {
    await signedIn();
    const ex = (await one<{ id: string }>("insert into exercises (name, muscle_group, equipment) values ('Squat', 'Quads', 'barbell') returning id")).id;
    const s = (await one<{ id: string }>("insert into workout_sessions default values returning id")).id;
    const set = (rir: number, position: number) =>
      db.query("insert into sets (session_id, exercise_id, position, reps, weight_kg, rir) values ($1, $2, $3, 5, 100, $4)", [s, ex, position, rir]);
    await set(5, 0);
    await expect(set(6, 1)).rejects.toThrow("sets_rir_check");
    expect(await rows("select rir from sets")).toEqual([{ rir: 5 }]);
  });

  it("ABV keeps two decimals and an intake's strength three", async () => {
    await signedIn();
    const cider = (
      await one<{ id: string }>(
        "insert into foods (name, unit, kcal_100g, protein_100g, carbs_100g, fat_100g, substance, abv) values ('Cider', 'ml', 50, 0, 5, 0, 'alcohol', 4.75) returning id",
      )
    ).id;
    await db.query("select log_food_entry('2026-11-01', 'Cider', null, null, $1)", [JSON.stringify([{ food_id: cider, grams: 330 }])]);
    expect(await rows("select abv::text from foods union all select abv::text from food_entry_items")).toEqual([{ abv: "4.75" }, { abv: "4.75" }]);
    await db.query("select save_intake_product(gen_random_uuid(), 'nicotine', 'Pouch', 'pouch', 1, '[]', 0.125, 'mg')");
    await db.query(
      "insert into intake_entries (substance, name, unit, dose, strength, strength_unit, taken_at) values ('nicotine', 'Pouch', 'pouch', 1, 12345.125, 'mg', now())",
    );
    expect(await rows("select strength::text from intake_products union all select strength::text from intake_entries")).toEqual([
      { strength: "0.125" },
      { strength: "12345.125" },
    ]);
  });
});

describe("a dose's weight to 0.01 g (E3)", () => {
  it("serving, default amount, logged and meal grams keep two decimals", async () => {
    await signedIn();
    const oil = (
      await one<{ id: string }>(
        "insert into foods (name, kcal_100g, protein_100g, carbs_100g, fat_100g, substance, serving, default_grams) values ('Fish oil', 900, 0, 0, 100, 'supplement', 1.43, 1.43) returning id",
      )
    ).id;
    const entry = (
      await one<{ id: string }>("select log_food_entry('2026-11-01', 'Fish oil', null, null, $1) as id", [
        JSON.stringify([{ food_id: oil, grams: 2.86 }]),
      ])
    ).id;
    await db.query("select save_meal(null, 'Pills', $1)", [JSON.stringify([{ food_id: oil, grams: 99999.99 }])]);
    expect(await one("select serving::text, default_grams::text from foods where id = $1", [oil])).toEqual({
      serving: "1.43",
      default_grams: "2.86",
    });
    expect(await one("select grams::text, serving::text from food_entry_items where entry_id = $1", [entry])).toEqual({
      grams: "2.86",
      serving: "1.43",
    });
    expect(await rows("select grams::text from meal_items")).toEqual([{ grams: "99999.99" }]);
  });
});

describe("a mixed food's recipe (Food plan step 2c)", () => {
  it("saves a mix's recipe as sent, keeps it when a save leaves the key out (the web's form), and clears it with null", async () => {
    await signedIn();
    const recipe = [{ fineli: "110", grams: 45.25, typed: true }, { fineli: "30", grams: 1.2, typed: false }];
    const id = (await one<{ save_food: string }>("select save_food(null, $1)", [
      JSON.stringify({ name: "Bun", kcal_100g: 300, protein_100g: 9, carbs_100g: 50, fat_100g: 7, recipe }),
    ])).save_food;
    const read = async () => (await one<{ recipe: unknown }>("select recipe from foods where id = $1", [id])).recipe;
    expect(await read()).toEqual(recipe);
    // The web's label has every key but this one: the recipe stays.
    await db.query("select save_food($1, $2, true)", [
      id,
      JSON.stringify({ name: "Bun", unit: "g", kcal_100g: 310, protein_100g: 9, carbs_100g: 50, fat_100g: 7, fiber_100g: null, default_grams: null, micros: [], substance: null, abv: null, serving: null, kcal_auto: false }),
    ]);
    expect(await read()).toEqual(recipe);
    // The version replaced is kept with its recipe.
    const kept = await rows<{ data: { recipe: unknown } }>("select data from foods_history where food_id = $1", [id]);
    expect(kept.at(-1)?.data.recipe).toEqual(recipe);
    await db.query("select save_food($1, $2)", [id, JSON.stringify({ recipe: null })]);
    expect(await read()).toBeNull();
    await expect(db.query("select save_food($1, $2)", [id, JSON.stringify({ recipe: { fineli: "110" } })])).rejects.toThrow();
  });
});

describe("a food's barcode (Food plan step 3)", () => {
  it("saves the barcode and source as sent, keeps them when a save leaves the keys out, and refuses a bad one", async () => {
    await signedIn();
    const recipe = [{ fineli: "06.542", table: "matvaretabellen", grams: 3, typed: true }];
    const id = (await one<{ save_food: string }>("select save_food(null, $1)", [
      JSON.stringify({
        name: "Test bar", kcal_100g: 362, protein_100g: 12, carbs_100g: 60, fat_100g: 6.5,
        barcode: "00012345", catalog_source: "openfoodfacts", recipe,
      }),
    ])).save_food;
    const read = async () =>
      await one<{ barcode: string | null; catalog_source: string | null; recipe: unknown }>(
        "select barcode, catalog_source, recipe from foods where id = $1",
        [id],
      );
    expect(await read()).toEqual({ barcode: "00012345", catalog_source: "openfoodfacts", recipe });
    // The web's label has neither key: both stay.
    await db.query("select save_food($1, $2)", [id, JSON.stringify({ name: "Test bar", kcal_100g: 360 })]);
    expect(await read()).toEqual({ barcode: "00012345", catalog_source: "openfoodfacts", recipe });
    // Two foods may share a code.
    await db.query("select save_food(null, $1)", [
      JSON.stringify({ name: "Test bar 2", kcal_100g: 1, protein_100g: 0, carbs_100g: 0, fat_100g: 0, barcode: "00012345" }),
    ]);
    await db.query("select save_food($1, $2)", [id, JSON.stringify({ barcode: null, catalog_source: null })]);
    expect(await read()).toEqual({ barcode: null, catalog_source: null, recipe });
    for (const bad of [{ barcode: "1234567" }, { barcode: "123456789012345" }, { barcode: "0001234a" }, { catalog_source: "web" }]) {
      await expect(db.query("select save_food($1, $2)", [id, JSON.stringify(bad)])).rejects.toThrow();
    }
  });
});

describe("a food's brand (2026-11-16)", () => {
  it("saves it, keeps it when a save leaves the key out (the web's form), and snapshots it in logs like the name", async () => {
    await signedIn();
    const id = (await one<{ save_food: string }>("select save_food(null, $1)", [
      JSON.stringify({ name: "Oat flakes", brand: "Testbrand", kcal_100g: 370, protein_100g: 13, carbs_100g: 60, fat_100g: 7 }),
    ])).save_food;
    const read = () => one("select name, brand from foods where id = $1", [id]);
    expect(await read()).toEqual({ name: "Oat flakes", brand: "Testbrand" });
    // The web's label has no brand key: it stays.
    await db.query("select save_food($1, $2)", [id, JSON.stringify({ name: "Oat flakes", kcal_100g: 371 })]);
    expect(await read()).toEqual({ name: "Oat flakes", brand: "Testbrand" });

    const entry = (
      await one<{ id: string }>("select log_food_entry('2026-11-01', 'Breakfast', null, null, $1) as id", [JSON.stringify([{ food_id: id, grams: 60 }])])
    ).id;
    const logged = () => one("select name, brand from food_entry_items where entry_id = $1", [entry]);
    expect(await logged()).toEqual({ name: "Oat flakes", brand: "Testbrand" });

    // Only new logs: the past log keeps its name and brand, also when its amount is edited.
    await db.query("select save_food($1, $2, false, null, false)", [id, JSON.stringify({ name: "Rolled oats", brand: null })]);
    await db.query("select update_food_entry($1, 'Breakfast', $2)", [entry, JSON.stringify([{ food_id: id, grams: 70 }])]);
    expect(await logged()).toEqual({ name: "Oat flakes", brand: "Testbrand" });
    // Every log (the default): the past log takes them.
    await db.query("select save_food($1, $2)", [id, JSON.stringify({ name: "Rolled oats" })]);
    expect(await logged()).toEqual({ name: "Rolled oats", brand: null });

    for (const bad of [{ brand: "" }, { brand: "x".repeat(81) }]) {
      await expect(db.query("select save_food($1, $2)", [id, JSON.stringify(bad)])).rejects.toThrow();
    }
  });
});

describe("food names in English only (migration 20261116144731)", () => {
  it("moves a saved English name into name, keeps the others, and drops name_en", async () => {
    const file = "20261116144731_food_names_english_only.sql";
    const old = await migratedDb(file);
    await old.asAdmin();
    const user = await old.user();
    await old.as(user);
    const food = async (name: string, en: string | null) =>
      (await old.query<{ id: string }>("insert into foods (name, name_en, kcal_100g) values ($1, $2, 100) returning id", [name, en])).rows[0].id;
    const both = await food("Kaurahiutale", "Oat flakes");
    const fiOnly = await food("Ruisleipä", null);
    const entry = (
      await old.query<{ id: string }>("select log_food_entry('2026-11-16', 'Breakfast', null, null, $1) as id", [
        JSON.stringify([{ food_id: both, grams: 60 }, { food_id: fiOnly, grams: 40 }]),
      ])
    ).rows[0].id;
    // A spaced English name is trimmed; an older log without name_en keeps its name.
    await old.query("update food_entry_items set name_en = ' Oat flakes ' where food_id = $1", [both]);

    await old.asAdmin();
    await old.exec(migration(file));
    await old.as(user);

    const names = async (sql: string, p: unknown[]) => (await old.query<{ name: string }>(sql, p)).rows.map((r) => r.name);
    expect(await names("select name from foods where id = any($1) order by name", [[both, fiOnly]])).toEqual(["Oat flakes", "Ruisleipä"]);
    expect(await names("select name from food_entry_items where entry_id = $1 order by position", [entry])).toEqual(["Oat flakes", "Ruisleipä"]);
    const columns = await old.query("select table_name from information_schema.columns where column_name = 'name_en' and table_schema = 'public'");
    expect(columns.rows).toEqual([]);
    // The functions still run without the column.
    await old.query("select save_food($1, $2)", [both, JSON.stringify({ brand: "Testbrand" })]);
    await old.query("select update_food_entry($1, 'Breakfast', $2)", [entry, JSON.stringify([{ food_id: both, grams: 70 }])]);
    expect((await old.query("select name, brand from food_entry_items where entry_id = $1", [entry])).rows).toEqual([
      { name: "Oat flakes", brand: "Testbrand" },
    ]);
  });
});
