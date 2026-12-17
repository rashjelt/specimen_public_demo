/**
 * Late doses step 2 (2026-11-25): a supplement's half-life (half_life_hours,
 * null = none, above 0 and at most 100) and its effect on sleep
 * (sleep_effect, null = negative, or 'positive'), on Library items and on
 * foods. Kept as typed, never a new label version. Same PGlite stand-in as
 * functions.test.ts.
 */
import { beforeAll, describe, expect, it } from "vitest";
import { migratedDb, type Db } from "./pglite";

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

const product = "99999999-9999-4999-8999-999999999999";

describe("late dose settings", () => {
  it("start empty, keep the half-life as typed, and refuse 0, over 100 or another effect", async () => {
    await signedIn();
    await db.query("select save_intake_product($1, 'supplement', 'Stimulant', 'dose', 1, '[]', 100, 'mg', true)", [product]);
    const read = async () =>
      (await db.query("select half_life_hours::float as h, sleep_effect as effect from intake_products where id = $1", [product]))
        .rows[0];
    expect(await read()).toEqual({ h: null, effect: null });
    await db.query("update intake_products set half_life_hours = 8.25, sleep_effect = 'positive' where id = $1", [product]);
    expect(await read()).toEqual({ h: 8.25, effect: "positive" });
    await db.query("update intake_products set half_life_hours = 100, sleep_effect = null where id = $1", [product]);
    expect(await read()).toEqual({ h: 100, effect: null });
    await expect(db.query("update intake_products set half_life_hours = 0 where id = $1", [product])).rejects.toThrow();
    await expect(db.query("update intake_products set half_life_hours = 100.5 where id = $1", [product])).rejects.toThrow();
    await expect(db.query("update intake_products set sleep_effect = 'negative' where id = $1", [product])).rejects.toThrow();
    expect(await read()).toEqual({ h: 100, effect: null });
    // Not part of the label: no earlier version is kept for them.
    expect((await db.query("select * from intake_products_history")).rows).toHaveLength(0);
  });

  it("are on foods too, with the same checks, and a later save_food leaves them alone", async () => {
    await signedIn();
    const id = (
      await db.query<{ id: string }>(
        "insert into foods (name, kcal_100g, protein_100g, carbs_100g, fat_100g, substance) values ('Pre-workout', 20, 0, 5, 0, 'supplement') returning id",
      )
    ).rows[0].id;
    await db.query("update foods set half_life_hours = 5, sleep_effect = 'positive' where id = $1", [id]);
    await expect(db.query("update foods set half_life_hours = -1 where id = $1", [id])).rejects.toThrow();
    await expect(db.query("update foods set sleep_effect = '' where id = $1", [id])).rejects.toThrow();
    expect((await db.query("select * from foods_history")).rows).toHaveLength(0);
    await db.query("select save_food($1, $2)", [id, JSON.stringify({ kcal_100g: 25 })]);
    expect(
      (await db.query("select half_life_hours::float as h, sleep_effect as effect from foods where id = $1", [id])).rows,
    ).toEqual([{ h: 5, effect: "positive" }]);
  });

  it("still keep a version when the label changes", async () => {
    await signedIn();
    const p = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
    await db.query("select save_intake_product($1, 'supplement', 'Melatonin', 'dose', 1, '[]', 1, 'mg', true)", [p]);
    await db.query("update intake_products set half_life_hours = 1 where id = $1", [p]);
    await db.query("select save_intake_product($1, 'supplement', 'Melatonin', 'dose', 1, '[]', 3, 'mg', true)", [p]);
    expect((await db.query("select * from intake_products_history where product_id = $1", [p])).rows).toHaveLength(1);
  });
});
