/**
 * An exercise's muscle shares (2026-11-24): ¼, ½ or ¾ of a set for each
 * muscle it works indirectly, and since 2026-11-26 1 for a muscle it trains
 * fully besides the main one; only for muscles in secondary_muscles; null
 * means the phone's defaults. Same PGlite stand-in as functions.test.ts.
 */
import { beforeAll, describe, expect, it } from "vitest";
import { migratedDb, type Db } from "./pglite";

let db: Db;

beforeAll(async () => {
  db = await migratedDb();
}, 60_000);

async function exercise(): Promise<string> {
  await db.asAdmin();
  const user = await db.user();
  await db.as(user);
  return (
    await db.query<{ id: string }>(
      `insert into exercises (name, muscle_group, secondary_muscles, equipment, is_dumbbell, increment_kg)
       values ('Lat Pulldown (Cable)', 'Back', '{Biceps,Forearms}', 'Cable', false, 5) returning id`,
    )
  ).rows[0].id;
}

describe("exercise shares", () => {
  it("start null and keep ¼, ½ and ¾ for its own secondary muscles", async () => {
    const id = await exercise();
    const read = async () => (await db.query("select secondary_shares as s from exercises where id = $1", [id])).rows[0];
    expect(await read()).toEqual({ s: null });
    await db.query(`update exercises set secondary_shares = '{"Biceps": 0.75, "Forearms": 0.25}' where id = $1`, [id]);
    expect(await read()).toEqual({ s: { Biceps: 0.75, Forearms: 0.25 } });
  });

  it("keep a full set (1) for a muscle it lists", async () => {
    const id = await exercise();
    await db.query(`update exercises set secondary_shares = '{"Biceps": 1, "Forearms": 0.75}' where id = $1`, [id]);
    const row = (await db.query("select secondary_shares as s from exercises where id = $1", [id])).rows[0];
    expect(row).toEqual({ s: { Biceps: 1, Forearms: 0.75 } });
  });

  it("refuse another value, a muscle it doesn't list, or a non-object", async () => {
    const id = await exercise();
    for (const bad of ['{"Biceps": 0.6}', '{"Biceps": 1.25}', '{"Biceps": "0.5"}', '{"Chest": 0.5}', '{"Chest": 1}', "[0.5]"]) {
      await expect(db.query("update exercises set secondary_shares = $2::jsonb where id = $1", [id, bad])).rejects.toThrow();
    }
    // Removing a muscle that has a share is refused until its share goes too.
    await db.query(`update exercises set secondary_shares = '{"Biceps": 0.5}' where id = $1`, [id]);
    await expect(db.query("update exercises set secondary_muscles = '{Forearms}' where id = $1", [id])).rejects.toThrow();
  });
});
