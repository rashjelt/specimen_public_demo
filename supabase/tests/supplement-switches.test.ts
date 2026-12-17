/**
 * A supplement's two switches (2026-11-21): Affects sleep and recovery
 * (affects_sleep_hours, null = off) and Show in Insights (in_insights), on
 * Library items and on foods. Kept as typed, never a new label version.
 * Same PGlite stand-in as functions.test.ts.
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

const product = "88888888-8888-4888-8888-888888888888";

describe("supplement switches", () => {
  it("start off and shown, keep the hours as typed, and refuse 0 or more than 24", async () => {
    await signedIn();
    await db.query("select save_intake_product($1, 'supplement', 'Stimulant', 'dose', 1, '[]', 10, 'mg', true)", [product]);
    const read = async () =>
      (await db.query("select affects_sleep_hours::float as h, in_insights as shown from intake_products where id = $1", [product])).rows[0];
    expect(await read()).toEqual({ h: null, shown: true });
    await db.query("update intake_products set affects_sleep_hours = 15.5, in_insights = false where id = $1", [product]);
    expect(await read()).toEqual({ h: 15.5, shown: false });
    await expect(db.query("update intake_products set affects_sleep_hours = 0 where id = $1", [product])).rejects.toThrow();
    await expect(db.query("update intake_products set affects_sleep_hours = 24.5 where id = $1", [product])).rejects.toThrow();
    // Not part of the label: no earlier version is kept for them.
    expect((await db.query("select * from intake_products_history")).rows).toHaveLength(0);
  });

  it("are on foods too, and a later save_food leaves them alone", async () => {
    await signedIn();
    const id = (
      await db.query<{ id: string }>(
        "insert into foods (name, kcal_100g, protein_100g, carbs_100g, fat_100g, substance) values ('Pre-workout', 20, 0, 5, 0, 'supplement') returning id",
      )
    ).rows[0].id;
    await db.query("update foods set affects_sleep_hours = 8, in_insights = false where id = $1", [id]);
    expect((await db.query("select * from foods_history")).rows).toHaveLength(0);
    await db.query("select save_food($1, $2)", [id, JSON.stringify({ kcal_100g: 25 })]);
    expect((await db.query("select affects_sleep_hours::float as h, in_insights as shown from foods where id = $1", [id])).rows).toEqual([
      { h: 8, shown: false },
    ]);
  });
});
