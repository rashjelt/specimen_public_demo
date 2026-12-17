/**
 * Apple Health step 3 (2026-11-18): the Watch's VO2 max, breathing rate
 * and wrist temperature, one row per Apple Health sample keyed by its id;
 * Watch workouts into workouts/runs keyed the same way. Each user's own,
 * synced. Same PGlite stand-in as functions.test.ts.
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

const reading = (id: string, kind: string, value: number) =>
  db.query(
    `insert into watch_readings (id, kind, measured_at, ended_at, value, device)
     values ($1, $2, '2026-11-18T03:00:00Z', '2026-11-18T05:00:00Z', $3, 'Watch7,1')
     on conflict (id) do update set value = excluded.value returning *`,
    [id, kind, value],
  );

describe("watch_readings", () => {
  it("keeps a sample as recorded, and a re-import of its id updates it", async () => {
    const me = await signedIn();
    const id = "6f1c2a3e-0000-4000-8000-000000000001";
    await reading(id, "wrist_temperature", 35.82);
    const row = (await reading(id, "wrist_temperature", 35.91)).rows[0] as Record<string, unknown>;
    expect(row).toMatchObject({ user_id: me, kind: "wrist_temperature", value: 35.91, device: "Watch7,1" });
    expect((await db.query("select count(*)::int as n from watch_readings")).rows).toEqual([{ n: 1 }]);
  });

  it("takes only the three kinds and a value above 0", async () => {
    await signedIn();
    await expect(reading("6f1c2a3e-0000-4000-8000-000000000002", "steps", 10)).rejects.toThrow();
    await expect(reading("6f1c2a3e-0000-4000-8000-000000000003", "vo2_max", 0)).rejects.toThrow();
    await expect(reading("6f1c2a3e-0000-4000-8000-000000000004", "vo2_max", 41.3)).resolves.toBeTruthy();
    await expect(reading("6f1c2a3e-0000-4000-8000-000000000005", "breathing_rate", 14.5)).resolves.toBeTruthy();
  });

  it("is each user's own and is synced", async () => {
    await signedIn();
    await reading("6f1c2a3e-0000-4000-8000-000000000006", "vo2_max", 40);
    const other = await signedIn();
    expect((await db.query("select * from watch_readings")).rows).toHaveLength(0);
    await reading("6f1c2a3e-0000-4000-8000-000000000007", "vo2_max", 42);
    const rows = (await db.query<{ user_id: string; change_xid: string }>("select user_id, change_xid from watch_readings")).rows;
    expect(rows.map((r) => r.user_id)).toEqual([other]);
    expect(Number(rows[0].change_xid)).toBeGreaterThan(0);
  });

  it("a Watch workout's row is keyed by its Apple Health id and deletes by it", async () => {
    await signedIn();
    const id = "6f1c2a3e-0000-4000-8000-000000000008";
    const upsert = (kcal: number) =>
      db.query(
        `insert into workouts (id, source, kind, activity, started_at, ended_at, duration_s, active_kcal, avg_hr, max_hr)
         values ($1, 'apple_health', 'strength', 'Traditional Strength Training', '2026-11-14T16:10:00Z', '2026-11-14T17:08:00Z', 3480, $2, 118, 157)
         on conflict (id) do update set active_kcal = excluded.active_kcal`,
        [id, kcal],
      );
    await upsert(373);
    await upsert(380);
    expect((await db.query("select active_kcal from workouts")).rows).toEqual([{ active_kcal: 380 }]);
    await db.query("delete from workouts where id = $1", [id]);
    expect((await db.query("select count(*)::int as n from workouts")).rows).toEqual([{ n: 0 }]);
  });
});
