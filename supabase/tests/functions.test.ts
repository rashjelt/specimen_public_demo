/**
 * The database functions and RLS, run on every migration in PGlite (review
 * 2026-11-02, T2). Each test signs in as its own new user, so tests don't
 * see each other's rows.
 */
import { beforeAll, describe, expect, it } from "vitest";
import { migratedDb, type Db } from "./pglite";

let db: Db;

beforeAll(async () => {
  db = await migratedDb();
}, 60_000);

/** A signed-in user of their own. */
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

async function food(name = "Oats", extra = ""): Promise<string> {
  const r = await one<{ id: string }>(
    `insert into foods (name, kcal_100g, protein_100g, carbs_100g, fat_100g ${extra ? `, ${extra.split("=")[0]}` : ""})
     values ($1, 380, 13, 60, 7 ${extra ? `, '${extra.split("=")[1]}'` : ""}) returning id`,
    [name],
  );
  return r.id;
}

describe("row level security", () => {
  it("keeps every user's rows to themselves, also through the functions", async () => {
    const a = await signedIn();
    const oats = await food();
    await db.query("select log_food_entry('2026-11-01', 'Breakfast', null, null, $1)", [JSON.stringify([{ food_id: oats, grams: 80 }])]);
    expect(await rows("select * from food_entries")).toHaveLength(1);

    const b = await signedIn();
    expect(b).not.toBe(a);
    expect(await rows("select * from foods")).toHaveLength(0);
    expect(await rows("select * from food_entries")).toHaveLength(0);
    // Another user's food can't be logged by id: its label isn't readable.
    await expect(
      db.query("select log_food_entry('2026-11-01', 'Theirs', null, null, $1)", [JSON.stringify([{ food_id: oats, grams: 80 }])]),
    ).rejects.toThrow();
    // A row can't be written for someone else.
    await expect(db.query("insert into body_weights (user_id, kg, measured_at, source) values ($1, 80, now(), 'manual')", [a])).rejects.toThrow();

    await db.as(null);
    expect(await rows("select * from foods")).toHaveLength(0);
  });
});

describe("food_day_marks", () => {
  it("one answer per day, yours only, fasted or not logged", async () => {
    const a = await signedIn();
    await db.query("insert into food_day_marks (day, status) values ('2026-11-07', 'fasted')");
    await db.query(
      "insert into food_day_marks (day, status) values ('2026-11-07', 'not_logged') on conflict (user_id, day) do update set status = excluded.status",
    );
    expect(await rows("select day::text, status from food_day_marks")).toEqual([{ day: "2026-11-07", status: "not_logged" }]);
    await expect(db.query("insert into food_day_marks (day, status) values ('2026-11-06', 'maybe')")).rejects.toThrow();
    await signedIn();
    expect(await rows("select * from food_day_marks")).toHaveLength(0);
    await expect(db.query("insert into food_day_marks (user_id, day, status) values ($1, '2026-11-05', 'fasted')", [a])).rejects.toThrow();
  });
});

describe("oura_documents_synced_idx", () => {
  it("the latest save per user is read from the index", async () => {
    await db.asAdmin();
    const [idx] = await rows<{ indexdef: string }>("select indexdef from pg_indexes where indexname = 'oura_documents_synced_idx'");
    expect(idx.indexdef).toContain("(user_id, synced_at DESC)");
  });
});

describe("log_food_entry", () => {
  it("logs once per phone id (an offline replay changes nothing) and snapshots the label", async () => {
    await signedIn();
    const oats = await food();
    const id = "11111111-1111-4111-8111-111111111111";
    const items = JSON.stringify([{ food_id: oats, grams: 80 }]);
    for (let i = 0; i < 2; i++) {
      await db.query("select log_food_entry('2026-11-01', 'Breakfast', null, null, $1, $2)", [items, id]);
    }
    expect(await rows("select id from food_entries")).toEqual([{ id }]);
    const item = await one<{ name: string; kcal_100g: string }>("select name, kcal_100g from food_entry_items");
    expect(item.name).toBe("Oats");
    expect(Number(item.kcal_100g)).toBe(380);
  });
});

describe("save_session_sets", () => {
  it("replaces a session's sets in one go and keeps the old ones when the new ones are refused", async () => {
    await signedIn();
    const ex = await one<{ id: string }>(
      "insert into exercises (name, muscle_group, equipment) values ('Squat', 'Quads', 'barbell') returning id",
    );
    const s = await one<{ id: string }>("insert into workout_sessions default values returning id");
    const set = (reps: number) => ({ exercise_id: ex.id, position: 0, reps, weight_kg: 100, is_warmup: false, rir: null });
    await db.query("select save_session_sets($1, $2)", [s.id, JSON.stringify([set(5), set(5)])]);
    await db.query("select save_session_sets($1, $2)", [s.id, JSON.stringify([set(8)])]);
    expect(await rows("select reps from sets")).toEqual([{ reps: 8 }]);

    await expect(db.query("select save_session_sets($1, $2)", [s.id, JSON.stringify([set(-1)])])).rejects.toThrow();
    expect(await rows("select reps from sets")).toEqual([{ reps: 8 }]);
  });
});

describe("set_routine_items", () => {
  it("sets a list as a whole, in the given order, and a replay is harmless", async () => {
    await signedIn();
    const p = async (name: string) =>
      (await one<{ id: string }>("insert into intake_products (substance, name, unit) values ('supplement', $1, 'dose') returning id", [name])).id;
    const [d, m] = [await p("Vitamin D"), await p("Magnesium")];
    const items = [
      { id: "22222222-2222-4222-8222-222222222222", product_id: m, food_id: null },
      { id: "33333333-3333-4333-8333-333333333333", product_id: d, food_id: null },
    ];
    for (let i = 0; i < 2; i++) await db.query("select set_routine_items('am', $1)", [JSON.stringify(items)]);
    expect(await rows("select product_id, position from intake_routine_items order by position")).toEqual([
      { product_id: m, position: 0 },
      { product_id: d, position: 1 },
    ]);
    await db.query("select set_routine_items('am', $1)", [JSON.stringify(items.slice(1))]);
    expect(await rows("select product_id, position from intake_routine_items")).toEqual([{ product_id: d, position: 0 }]);
  });
});

describe("set_supplement_daily", () => {
  it("moves PM onto the end of AM once (an item on both stays once), and back leaves everything on AM", async () => {
    await signedIn();
    const p = async (name: string) =>
      (await one<{ id: string }>("insert into intake_products (substance, name, unit) values ('supplement', $1, 'dose') returning id", [name])).id;
    const [d, m, z] = [await p("Vitamin D"), await p("Magnesium"), await p("Zinc")];
    const item = (n: number, product_id: string) => ({ id: `4444444${n}-4444-4444-8444-444444444444`, product_id, food_id: null });
    await db.query("select set_routine_items('am', $1)", [JSON.stringify([item(1, d), item(2, z)])]);
    await db.query("select set_routine_items('pm', $1)", [JSON.stringify([item(3, m), item(4, z)])]);
    // Logs ticked before the change keep their list; Daily ticks are logged as 'daily'.
    const take = (product: string, routine: string) =>
      db.query("insert into intake_entries (substance, product_id, name, unit, dose, taken_at, routine) values ('supplement', $1, 'x', 'dose', 1, now(), $2)", [product, routine]);
    await take(d, "am");
    await take(m, "pm");

    for (let i = 0; i < 2; i++) await db.query("select set_supplement_daily(true)");
    await take(d, "daily");
    await expect(take(d, "evening")).rejects.toThrow();
    expect(await rows("select routine from intake_entries order by routine")).toEqual([{ routine: "am" }, { routine: "daily" }, { routine: "pm" }]);
    expect(await rows("select routine, product_id, position from intake_routine_items order by position")).toEqual([
      { routine: "am", product_id: d, position: 0 },
      { routine: "am", product_id: z, position: 1 },
      { routine: "am", product_id: m, position: 2 },
    ]);
    expect(
      await one("select supplement_daily, show_caffeine, show_nicotine, show_night_out, show_rir, show_supplements, show_photos from profile"),
    ).toEqual({
      supplement_daily: true,
      show_caffeine: true,
      show_nicotine: true,
      show_night_out: true,
      // Off by default since 2026-11-13.
      show_rir: false,
      show_supplements: true,
      show_photos: true,
    });

    await db.query("select set_supplement_daily(false)");
    expect(await rows("select routine from intake_routine_items where routine = 'pm'")).toHaveLength(0);
    expect(await one("select supplement_daily from profile")).toEqual({ supplement_daily: false });
  });
});

describe("drink servings on logged items", () => {
  it("a log keeps the serving size it was logged with, also when the entry is edited", async () => {
    await signedIn();
    const wine = (
      await one<{ id: string }>(
        `insert into foods (name, unit, kcal_100g, protein_100g, carbs_100g, fat_100g, substance, abv, serving)
         values ('Wine', 'ml', 70, 0, 1, 0, 'alcohol', 12, 150) returning id`,
      )
    ).id;
    const entry = (
      await one<{ id: string }>("select log_food_entry('2026-11-08', 'Wine', null, now(), $1) as id", [
        JSON.stringify([{ food_id: wine, grams: 300 }]),
      ])
    ).id;
    expect(await one("select serving from food_entry_items where entry_id = $1", [entry])).toEqual({ serving: "150.00" });

    // A bigger glass from now on: the old log keeps 150 ml, also after editing its amount; a new log takes 200 ml.
    await db.query("select save_food($1, $2)", [wine, JSON.stringify({ serving: 200 })]);
    expect(await one("select serving from food_entry_items where entry_id = $1", [entry])).toEqual({ serving: "150.00" });
    await db.query("select update_food_entry($1, 'Wine', $2)", [entry, JSON.stringify([{ food_id: wine, grams: 450 }])]);
    expect(await one("select grams, serving from food_entry_items where entry_id = $1", [entry])).toEqual({ grams: "450.00", serving: "150.00" });
    const later = (
      await one<{ id: string }>("select log_food_entry('2026-11-08', 'Wine', null, now(), $1) as id", [
        JSON.stringify([{ food_id: wine, grams: 200 }]),
      ])
    ).id;
    expect(await one("select serving from food_entry_items where entry_id = $1", [later])).toEqual({ serving: "200.00" });
  });

  it("Log alcohol is Food by default and can be set to Substances", async () => {
    const me = await signedIn();
    await db.query("insert into profile (user_id) values ($1)", [me]);
    expect(await one("select alcohol_on_substances from profile")).toEqual({ alcohol_on_substances: false });
    await db.query("update profile set alcohol_on_substances = true");
    expect(await one("select alcohol_on_substances from profile")).toEqual({ alcohol_on_substances: true });
  });
});

describe("profile.accent_color", () => {
  it("takes a lower-case #rrggbb or null, nothing else, and keeps its history", async () => {
    const me = await signedIn();
    await db.query("insert into profile (user_id, accent_color) values ($1, '#0b7372')", [me]);
    expect(await one("select accent_color from profile")).toEqual({ accent_color: "#0b7372" });
    for (const bad of ["#0B7372", "0b7372", "#0b737", "red", "#0b7372;color:red"]) {
      await expect(db.query("update profile set accent_color = $1", [bad])).rejects.toThrow();
    }
    await db.query("update profile set accent_color = null");
    expect(await one("select accent_color from profile")).toEqual({ accent_color: null });
    expect(
      await rows("select data->>'accent_color' as c from profile_history order by changed_at, id"),
    ).toEqual([{ c: "#0b7372" }, { c: null }]);
  });
});

describe("profile.sex", () => {
  it("takes female, male, intersex, unspecified or null, nothing else", async () => {
    const me = await signedIn();
    await db.query("insert into profile (user_id, sex) values ($1, 'intersex')", [me]);
    expect(await one("select sex from profile")).toEqual({ sex: "intersex" });
    for (const ok of ["female", "male", "unspecified", null]) await db.query("update profile set sex = $1", [ok]);
    for (const bad of ["other", "Female", ""]) {
      await expect(db.query("update profile set sex = $1", [bad])).rejects.toThrow();
    }
    expect(await one("select sex from profile")).toEqual({ sex: null });
  });
});

describe("nutrition_targets.deficit_kcal", () => {
  it("takes a deficit or a surplus up to 1 000 kcal either way", async () => {
    await signedIn();
    await db.query("insert into nutrition_targets (deficit_kcal) values (-500)");
    expect(await one("select deficit_kcal from nutrition_targets")).toEqual({ deficit_kcal: -500 });
    for (const ok of [-1000, 0, 1000]) await db.query("update nutrition_targets set deficit_kcal = $1", [ok]);
    for (const bad of [-1001, 1001]) {
      await expect(db.query("update nutrition_targets set deficit_kcal = $1", [bad])).rejects.toThrow();
    }
    expect(await one("select deficit_kcal from nutrition_targets")).toEqual({ deficit_kcal: 1000 });
  });
});

describe("settle_night and delete_night", () => {
  it("moves food logged after 04:00 back to the next day, then removes the night", async () => {
    await signedIn();
    const night = await one<{ id: string }>(
      "insert into nights (day, started_at) values ('2026-10-31', '2026-10-31T19:00:00Z') returning id",
    );
    const beer = await food("Beer");
    // Logged into the night's day at 05:30 local (03:30Z).
    await db.query("select log_food_entry('2026-10-31', 'Beer', null, '2026-11-01T03:30:00Z', $1)", [
      JSON.stringify([{ food_id: beer, grams: 500 }]),
    ]);
    const boundary = "2026-11-01T02:00:00Z"; // 04:00 local
    await db.query("select delete_night($1, $2)", [night.id, boundary]);
    expect(await rows("select day::text from food_entries")).toEqual([{ day: "2026-11-01" }]);
    expect(await rows("select * from nights")).toHaveLength(0);
    // Again (an offline replay): nothing to do.
    await db.query("select delete_night($1, $2)", [night.id, boundary]);
  });
});

describe("save_food", () => {
  it("takes only label columns, updates logged snapshots, and keeps keys left out", async () => {
    const me = await signedIn();
    const id = (await one<{ save_food: string }>("select save_food(null, $1)", [
      JSON.stringify({ name: "Rice", kcal_100g: 350, protein_100g: 7, carbs_100g: 78, fat_100g: 1, fiber_100g: 1.3, archived: true, user_id: "00000000-0000-4000-8000-000000000000" }),
    ])).save_food;
    const saved = await one<{ user_id: string; archived: boolean; unit: string }>("select user_id, archived, unit from foods where id = $1", [id]);
    expect(saved).toEqual({ user_id: me, archived: false, unit: "g" });

    await db.query("select log_food_entry('2026-11-01', 'Lunch', null, null, $1)", [JSON.stringify([{ food_id: id, grams: 150 }])]);
    await db.query("select save_food($1, $2)", [id, JSON.stringify({ name: "Basmati rice", kcal_100g: 355 })]);
    const f = await one<{ name: string; kcal_100g: string; fiber_100g: string }>("select name, kcal_100g, fiber_100g from foods where id = $1", [id]);
    expect([f.name, Number(f.kcal_100g), Number(f.fiber_100g)]).toEqual(["Basmati rice", 355, 1.3]);
    const item = await one<{ name: string; grams: string }>("select name, grams from food_entry_items");
    expect([item.name, Number(item.grams)]).toEqual(["Basmati rice", 150]);
  });

  it("puts a food turned into a supplement on No list, and takes it off every list when turned back", async () => {
    await signedIn();
    const id = await food("Creatine");
    await db.query("select save_food($1, $2, true)", [id, JSON.stringify({ substance: "supplement" })]);
    expect(await rows("select routine from intake_routine_items where food_id = $1", [id])).toEqual([{ routine: "none" }]);
    // Saved again as a supplement: no second row.
    await db.query("select save_food($1, $2, true)", [id, JSON.stringify({ name: "Creatine monohydrate" })]);
    expect(await rows("select routine from intake_routine_items where food_id = $1", [id])).toHaveLength(1);
    await db.query("select save_food($1, $2, true)", [id, JSON.stringify({ substance: null })]);
    expect(await rows("select * from intake_routine_items where food_id = $1", [id])).toHaveLength(0);
  });

  it("refuses a drink without an ABV, saving nothing", async () => {
    await signedIn();
    await expect(
      db.query("select save_food($1, $2)", [
        "44444444-4444-4444-8444-444444444444",
        JSON.stringify({ name: "Beer", unit: "ml", kcal_100g: 43, protein_100g: 0.5, carbs_100g: 3.6, fat_100g: 0, substance: "alcohol" }),
      ]),
    ).rejects.toThrow();
    expect(await rows("select * from foods")).toHaveLength(0);
  });
});

describe("save_intake_product and delete_substance", () => {
  it("updates logged entries' label, and Delete takes it off its lists and archives it", async () => {
    await signedIn();
    const id = "55555555-5555-4555-8555-555555555555";
    const save = (name: string) =>
      db.query("select save_intake_product($1, 'supplement', $2, 'dose', 1, '[]', 50, 'µg')", [id, name]);
    await save("Vitamin D");
    await db.query(
      "insert into intake_entries (substance, product_id, name, unit, dose, taken_at) values ('supplement', $1, 'Vitamin D', 'dose', 2, now())",
      [id],
    );
    await db.query("select set_routine_items('am', $1)", [JSON.stringify([{ id: "66666666-6666-4666-8666-666666666666", product_id: id, food_id: null }])]);
    await save("Vitamin D3");
    expect(await rows("select name, dose::float from intake_entries")).toEqual([{ name: "Vitamin D3", dose: 2 }]);

    await db.query("select delete_substance('product', $1)", [id]);
    const p = await one<{ archived: boolean; deleted_at: string | null }>("select archived, deleted_at from intake_products");
    expect(p.archived).toBe(true);
    expect(p.deleted_at).not.toBeNull();
    expect(await rows("select * from intake_routine_items")).toHaveLength(0);
    await expect(db.query("select delete_substance('other', $1)", [id])).rejects.toThrow("Unknown kind");
  });
});

describe("seeds", () => {
  it("seeds Substances presets and supplements once", async () => {
    await signedIn();
    const foods = [{ name: "Beer", unit: "ml", kcal_100g: 43, protein_100g: 0.5, carbs_100g: 3.6, fat_100g: 0, micros: [], substance: "alcohol", abv: 4.7, serving: 330, kcal_auto: true }];
    const products = [{ substance: "nicotine", name: "Pouch", unit: "pouch", default_dose: 1, content: [], strength: 6, strength_unit: "mg" }];
    const seed = async () => (await one<{ seed_substances: boolean }>("select seed_substances($1, $2)", [JSON.stringify(foods), JSON.stringify(products)])).seed_substances;
    expect(await seed()).toBe(true);
    expect(await seed()).toBe(false);
    expect(await rows("select name, default_grams::float from foods")).toEqual([{ name: "Beer", default_grams: 330 }]);

    const supps = [{ name: "Vitamin D", unit: "dose", routine: "am" }, { name: "Magnesium", unit: "dose", routine: "pm" }];
    const seedS = async () => (await one<{ seed_supplements: boolean }>("select seed_supplements($1)", [JSON.stringify(supps)])).seed_supplements;
    expect(await seedS()).toBe(true);
    expect(await seedS()).toBe(false);
    expect(
      await rows("select p.name, r.routine from intake_routine_items r join intake_products p on p.id = r.product_id order by r.routine"),
    ).toEqual([{ name: "Vitamin D", routine: "am" }, { name: "Magnesium", routine: "pm" }]);
  });
});

describe("purge_deleted_substances", () => {
  it("removes only that user's items deleted over 90 days ago, and only the service role may call it", async () => {
    const mine = await signedIn();
    const old = await food("Old drink", "substance=caffeine");
    const recent = await food("Recent drink", "substance=caffeine");
    await db.query("update foods set archived = true where id in ($1, $2)", [old, recent]);
    const theirs = await signedIn();
    const other = await food("Their drink", "substance=caffeine");
    await db.query("update foods set archived = true where id = $1", [other]);

    await db.asAdmin();
    await db.query("update foods set deleted_at = now() - interval '91 days' where id in ($1, $2)", [old, other]);
    await expect(db.query("select purge_deleted_substances($1)", [mine])).resolves.toBeDefined();
    expect((await rows<{ name: string }>("select name from foods where user_id in ($1, $2) order by name", [mine, theirs])).map((r) => r.name)).toEqual([
      "Recent drink",
      "Their drink",
    ]);

    await db.as(theirs);
    await expect(db.query("select purge_deleted_substances($1)", [theirs])).rejects.toThrow("permission denied");
  });
});
