/**
 * Oura wear time (2026-11-18): oura_daily's non_wear_s and class_5_min are
 * filled from the latest daily_activity record kept in oura_documents, as
 * sent; a day without a record, or with other value types, stays null.
 * Same PGlite stand-in as functions.test.ts.
 */
import { beforeAll, describe, expect, it } from "vitest";
import { migratedDb, migration, type Db } from "./pglite";

const FILE = "20261118183101_oura_wear_time.sql";
let db: Db;
let me: string;

beforeAll(async () => {
  db = await migratedDb(FILE);
  await db.asAdmin();
  me = await db.user();
  // The server writes Oura rows (service role); here as admin with the user.
  for (const day of ["2026-11-01", "2026-11-02", "2026-11-03"]) {
    await db.query("insert into oura_daily (user_id, day, raw) values ($1, $2, '{}')", [me, day]);
  }
  const doc = (id: string, day: string, data: object, at: string) =>
    db.query(
      "insert into oura_documents (user_id, kind, oura_id, day, data, synced_at) values ($1, 'daily_activity', $2, $3, $4, $5)",
      [me, id, day, JSON.stringify(data), at],
    );
  await doc("a-old", "2026-11-01", { non_wear_time: 9000, class_5_min: "000" }, "2026-11-01T10:00:00Z");
  await doc("a-new", "2026-11-01", { non_wear_time: 3600, class_5_min: "0011223345" }, "2026-11-02T10:00:00Z");
  await doc("b", "2026-11-02", { non_wear_time: "lots", class_5_min: 12 }, "2026-11-02T10:00:00Z");
  await db.query("insert into oura_documents (user_id, kind, oura_id, day, data) values ($1, 'daily_sleep', 's', '2026-11-03', $2)", [
    me, JSON.stringify({ non_wear_time: 1 }),
  ]);
  await db.exec(migration(FILE));
  await db.as(me);
}, 60_000);

const row = async (day: string) =>
  (await db.query("select non_wear_s, class_5_min from oura_daily where day = $1", [day])).rows[0];

describe("oura_daily wear time", () => {
  it("takes the latest daily_activity record's values as sent", async () => {
    expect(await row("2026-11-01")).toEqual({ non_wear_s: 3600, class_5_min: "0011223345" });
  });

  it("leaves other types and days without a daily_activity record null", async () => {
    expect(await row("2026-11-02")).toEqual({ non_wear_s: null, class_5_min: null });
    expect(await row("2026-11-03")).toEqual({ non_wear_s: null, class_5_min: null });
  });
});
