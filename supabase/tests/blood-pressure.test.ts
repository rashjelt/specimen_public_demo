/**
 * Blood pressure readings (batch C, 2026-11-11): saved as typed, a value
 * outside the limits refused, each user's own, the switch off by default.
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

const insert = (sys: number, dia: number, pulse: number | null = null, note: string | null = null) =>
  db.query(
    "insert into blood_pressure_readings (measured_at, systolic, diastolic, pulse, note, created_at) values ('2026-11-11T06:40:00Z', $1, $2, $3, $4, '2026-11-11T06:41:00Z') returning *",
    [sys, dia, pulse, note],
  );

describe("blood_pressure_readings", () => {
  it("keeps a reading as typed, with its note and logged moment", async () => {
    const me = await signedIn();
    const row = (await insert(128, 82, 61, "fasted, no stimulants")).rows[0] as Record<string, unknown>;
    expect(row).toMatchObject({ user_id: me, systolic: 128, diastolic: 82, pulse: 61, note: "fasted, no stimulants", source: "manual" });
    expect(new Date(row.created_at as string).toISOString()).toBe("2026-11-11T06:41:00.000Z");
  });

  it("refuses values outside the limits, decimals and systolic not above diastolic", async () => {
    await signedIn();
    for (const [sys, dia, pulse] of [
      [49, 40, null], [301, 80, null], [120, 29, null], [250, 201, null], [120, 80, 19], [120, 80, 251], [80, 80, null], [120.5, 80, null],
    ]) {
      await expect(insert(sys as number, dia as number, pulse as number | null)).rejects.toThrow();
    }
    await expect(insert(120, 80, null, "")).rejects.toThrow();
    await expect(insert(120, 80, null, "x".repeat(201))).rejects.toThrow();
    await expect(insert(300, 200, 250)).resolves.toBeTruthy();
    await expect(insert(50, 30, 20)).resolves.toBeTruthy();
  });

  it("is each user's own and is synced", async () => {
    await signedIn();
    await insert(120, 80);
    const other = await signedIn();
    expect((await db.query("select * from blood_pressure_readings")).rows).toHaveLength(0);
    await insert(118, 76);
    const rows = (await db.query<{ user_id: string; change_xid: string }>("select user_id, change_xid from blood_pressure_readings")).rows;
    expect(rows.map((r) => r.user_id)).toEqual([other]);
    expect(Number(rows[0].change_xid)).toBeGreaterThan(0);
  });

  it("Show Blood pressure is off by default", async () => {
    await signedIn();
    await db.query("insert into profile default values");
    expect((await db.query("select show_blood_pressure from profile")).rows).toEqual([{ show_blood_pressure: false }]);
  });
});

// Batch D: the caffeine-free night level lives on the profile too.
describe("profile.caffeine_free_level", () => {
  it("is normal by default and takes only the three levels", async () => {
    await signedIn();
    await db.query("insert into profile default values");
    expect((await db.query("select caffeine_free_level from profile")).rows).toEqual([{ caffeine_free_level: "normal" }]);
    await db.query("update profile set caffeine_free_level = 'liberal'");
    await expect(db.query("update profile set caffeine_free_level = 'strict'")).rejects.toThrow();
  });
});

// 2026-11-11: which caffeine half-life Specimen uses, and your own number as typed.
describe("profile.caffeine_half_life_source and _own_h", () => {
  it("is nights by default, keeps your number exactly and refuses one outside 1–24 h", async () => {
    await signedIn();
    await db.query("insert into profile default values");
    expect((await db.query("select caffeine_half_life_source, caffeine_half_life_own_h from profile")).rows).toEqual([
      { caffeine_half_life_source: "nights", caffeine_half_life_own_h: null },
    ]);
    await db.query("update profile set caffeine_half_life_source = 'own', caffeine_half_life_own_h = 5.25");
    expect((await db.query("select caffeine_half_life_own_h::text as h from profile")).rows).toEqual([{ h: "5.25" }]);
    await expect(db.query("update profile set caffeine_half_life_source = 'mine'")).rejects.toThrow();
    await expect(db.query("update profile set caffeine_half_life_own_h = 0.5")).rejects.toThrow();
    await expect(db.query("update profile set caffeine_half_life_own_h = 25")).rejects.toThrow();
  });
});
