/**
 * The iPhone app's sync (step 1b, migration 20261108160000_sync_tracking):
 * change stamps, tombstones, `sync_pull` and the optional child ids, in
 * PGlite. Each test signs in as its own new user.
 *
 * A late commit (a transaction that commits after a pull that ran while it
 * was open) needs two connections, which PGlite doesn't have. It is covered
 * by "an open transaction holds the watermark back": inside a transaction
 * that has written, the snapshot's xmin (the watermark) is at most that
 * transaction's id, so after it commits the next pull (`change_xid >=
 * watermark`) includes its rows. That is the same rule Postgres applies to
 * every other open transaction (xmin = the oldest one still running).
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

async function rows<T = Record<string, unknown>>(sql: string, params: unknown[] = []): Promise<T[]> {
  return (await db.query<T>(sql, params)).rows;
}

async function one<T = Record<string, unknown>>(sql: string, params: unknown[] = []): Promise<T> {
  return (await rows<T>(sql, params))[0];
}

type Change = { t: string; x: number; k: Record<string, unknown>; d: boolean; r: Record<string, unknown> | null };
type Page = { watermark: number; full: boolean; changes: Change[]; next: { x: number; t: string; k: unknown } | null };

async function page(since: number, after: unknown = null, limit = 1000): Promise<Page> {
  return (await one<{ p: Page }>("select sync_pull($1, $2, $3) as p", [since, after === null ? null : JSON.stringify(after), limit])).p;
}

/** Every page, as the phone pulls them: the first page's watermark is kept. */
async function pull(since: number, limit = 1000): Promise<{ watermark: number; changes: Change[]; pages: number }> {
  const first = await page(since, null, limit);
  const changes = [...first.changes];
  let next = first.next;
  let pages = 1;
  while (next) {
    const p = await page(since, next, limit);
    changes.push(...p.changes);
    next = p.next;
    pages++;
  }
  return { watermark: first.watermark, changes, pages };
}

const watermark = async () => (await one<{ w: string }>("select sync_watermark() as w")).w as unknown as number;

const keyOf = (c: Change) => `${c.t}:${JSON.stringify(c.k)}`;

/** The phone's apply step in miniature: changes in order, a deletion removes, a row replaces. */
function apply(local: Map<string, Record<string, unknown>>, changes: Change[]) {
  for (const c of changes) {
    if (c.d) local.delete(keyOf(c));
    else local.set(keyOf(c), c.r!);
  }
  return local;
}

const weight = async (kg: number, at = "2026-11-08T07:00:00Z") =>
  (await one<{ id: string }>("insert into body_weights (kg, measured_at, source) values ($1, $2, 'manual') returning id", [kg, at])).id;

describe("change stamps", () => {
  it("stamp inserts and real updates with the transaction id; an update that changes nothing keeps its stamp", async () => {
    await signedIn();
    const id = await weight(80);
    const a = await one<{ x: string; u: string }>("select change_xid as x, updated_at as u from body_weights where id = $1", [id]);
    expect(Number(a.x)).toBeGreaterThan(0);
    await db.query("update body_weights set kg = kg where id = $1", [id]);
    expect(await one("select change_xid as x from body_weights where id = $1", [id])).toEqual({ x: a.x });
    await db.query("update body_weights set kg = 81 where id = $1", [id]);
    const b = await one<{ x: string }>("select change_xid as x from body_weights where id = $1", [id]);
    expect(Number(b.x)).toBeGreaterThan(Number(a.x));
  });

  it("every synced table is tracked, and the server-only ones aren't", async () => {
    await db.asAdmin();
    const tracked = (
      await rows<{ name: string }>(
        "select c.relname as name from pg_trigger t join pg_class c on c.oid = t.tgrelid where t.tgname = 'zz_sync_stamp' order by 1",
      )
    ).map((r) => r.name);
    // 34 at step 1b, blood_pressure_readings since batch C, watch_readings
    // since Apple Health step 3.
    expect(tracked).toHaveLength(36);
    expect(tracked).toContain("blood_pressure_readings");
    expect(tracked).toContain("watch_readings");
    for (const name of [
      "oura_documents", "oura_tokens", "oura_oauth_states", "deleted_records", "sync_horizon", "foods_history", "intake_products_history",
    ]) {
      expect(tracked).not.toContain(name);
    }
  });

  it("the profile history ignores the stamp, as it ignored updated_at", async () => {
    const me = await signedIn();
    await db.query("insert into profile (user_id, height_cm) values ($1, 180)", [me]);
    await db.query("update profile set updated_at = now() + interval '1 minute'");
    await db.query("update profile set height_cm = 181");
    const history = await rows<{ h: string; x: string | null }>("select data->>'height_cm' as h, data->>'change_xid' as x from profile_history order by changed_at, id");
    expect(history).toEqual([{ h: "180.0", x: null }, { h: "181.0", x: null }]);
  });
});

describe("sync_pull", () => {
  it("returns what changed since the watermark, rows as PostgREST sends them (UTC), deletions as keys", async () => {
    await signedIn();
    const keep = await weight(80);
    const gone = await weight(79, "2026-11-07T07:00:00Z");
    const w = await watermark();
    await db.query("update body_weights set kg = 80.5 where id = $1", [keep]);
    await db.query("delete from body_weights where id = $1", [gone]);
    const { changes, watermark: w2 } = await pull(w);
    expect(changes.map((c) => [c.t, c.k, c.d])).toEqual([
      ["body_weights", { id: keep }, false],
      ["body_weights", { id: gone }, true],
    ]);
    expect(changes[0].r).toMatchObject({ id: keep, kg: 80.5, measured_at: "2026-11-08T07:00:00+00:00", source: "manual" });
    expect(changes[1].r).toBeNull();
    expect(w2).toBeGreaterThan(w);
    // Nothing new: an empty pull.
    expect((await pull(w2)).changes).toEqual([]);
  });

  it("ties in one transaction: one change_xid, a fixed order, and paging walks it once", async () => {
    await signedIn();
    const w = await watermark();
    await db.exec(`
      begin;
      insert into body_weights (kg, measured_at, source)
        select 70 + g, '2026-11-01T07:00:00Z'::timestamptz + g * interval '1 day', 'manual' from generate_series(1, 7) g;
      insert into food_day_marks (day, status) values ('2026-11-01', 'fasted'), ('2026-11-02', 'not_logged');
      delete from body_weights where kg = 71;
      commit;`);
    const all = await pull(w);
    expect(new Set(all.changes.map((c) => c.x)).size).toBe(1);
    expect(all.changes).toHaveLength(9); // 6 weights, 2 marks, 1 deletion
    const order = all.changes.map((c) => [c.t, JSON.stringify(c.k)]);
    expect(order).toEqual([...order].sort((a, b) => (a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0)));
    // Pages of 2: the same changes, each once, in the same order.
    const paged = await pull(w, 2);
    expect(paged.pages).toBe(5);
    expect(paged.changes.map(keyOf)).toEqual(all.changes.map(keyOf));
  });

  it("a deletion and a re-insert of one key come in change_xid order; a key that comes back loses its tombstone", async () => {
    await signedIn();
    const mark = (status: string) => db.query("insert into food_day_marks (day, status) values ('2026-11-05', $1)", [status]);
    const drop = () => db.query("delete from food_day_marks where day = '2026-11-05'");
    await mark("fasted");
    const w0 = await watermark();
    const phone = apply(new Map(), (await pull(0)).changes);
    expect(phone.size).toBe(1);

    // Deleted: the phone that pulls now removes it.
    await drop();
    const p1 = await pull(w0);
    expect(p1.changes.map((c) => c.d)).toEqual([true]);
    apply(phone, p1.changes);
    expect(phone.size).toBe(0);

    // Back again: its tombstone goes, the row comes.
    await mark("not_logged");
    expect(await rows("select * from deleted_records where table_name = 'food_day_marks'")).toHaveLength(0);
    const p2 = await pull(p1.watermark);
    expect(p2.changes.map((c) => [c.d, c.r?.status])).toEqual([[false, "not_logged"]]);
    apply(phone, p2.changes);
    expect([...phone.values()].map((r) => r.status)).toEqual(["not_logged"]);

    // Deleted and re-inserted in one transaction: only the row, for a phone at any watermark.
    await db.exec("begin; delete from food_day_marks where day = '2026-11-05'; insert into food_day_marks (day, status) values ('2026-11-05', 'fasted'); commit;");
    const p3 = await pull(w0);
    expect(p3.changes.map((c) => [c.d, c.r?.status])).toEqual([[false, "fasted"]]);
    // Inserted and deleted in one: only the deletion.
    await db.exec("begin; insert into food_day_marks (day, status) values ('2026-11-06', 'fasted'); delete from food_day_marks where day = '2026-11-06'; commit;");
    const p4 = await pull(p2.watermark);
    expect(p4.changes.filter((c) => (c.k as { day: string }).day === "2026-11-06").map((c) => c.d)).toEqual([true]);

    // Any phone, whatever it saw, ends with the server's rows.
    const fresh = apply(new Map(), (await pull(0)).changes);
    const server = await rows<{ day: string; status: string }>("select day::text, status from food_day_marks");
    expect([...fresh.values()].map((r) => [r.day, r.status])).toEqual(server.map((r) => [r.day, r.status]));
    expect([...apply(phone, p3.changes).values()].map((r) => r.status)).toEqual(["fasted"]);
  });

  it("a primary key that changes leaves a tombstone for the old key", async () => {
    await signedIn();
    await db.query("insert into food_day_marks (day, status) values ('2026-11-03', 'fasted')");
    const w = await watermark();
    await db.query("update food_day_marks set day = '2026-11-04'");
    const { changes } = await pull(w);
    expect(changes.map((c) => [(c.k as { day: string }).day, c.d])).toEqual([
      ["2026-11-03", true],
      ["2026-11-04", false],
    ]);
  });

  it("an open transaction holds the watermark back, so its late rows come with the next pull", async () => {
    await signedIn();
    await db.exec("begin");
    const id = await weight(77);
    const xid = Number((await one<{ x: string }>("select change_xid as x from body_weights where id = $1", [id])).x);
    const during = await page(0);
    await db.exec("commit");
    expect(during.watermark).toBeLessThanOrEqual(xid);
    expect((await pull(during.watermark)).changes.map((c) => c.k)).toContainEqual({ id });
  });

  it("RLS: a user never sees another user's rows or deletions", async () => {
    const a = await signedIn();
    const w = await watermark();
    const id = await weight(90);
    await weight(91, "2026-11-07T07:00:00Z");
    await db.query("delete from body_weights where id = $1", [id]);
    expect((await pull(w)).changes).toHaveLength(2);

    await signedIn();
    expect((await pull(0)).changes).toEqual([]);
    expect(await rows("select * from deleted_records")).toEqual([]);
    await expect(
      db.query("insert into deleted_records (user_id, table_name, pk, change_xid) values ($1, 'body_weights', '{}', 1)", [a]),
    ).rejects.toThrow();
    await expect(db.query("delete from deleted_records")).resolves.toBeDefined();
    await db.asAdmin();
    expect(await rows("select * from deleted_records where user_id = $1", [a])).toHaveLength(1);
  });

  it("a deleted account's cascade writes no tombstones; a cascade from any other parent still does", async () => {
    const me = await signedIn();
    const other = await signedIn();
    await weight(70);
    await db.as(me);
    await weight(71);
    const ex = (await one<{ id: string }>("insert into exercises (name, muscle_group, equipment) values ('Squat', 'Quads', 'barbell') returning id")).id;
    const session = (await one<{ id: string }>("insert into workout_sessions default values returning id")).id;
    const set = (await one<{ id: string }>("insert into sets (session_id, exercise_id, reps, weight_kg) values ($1, $2, 5, 100) returning id", [session, ex])).id;
    // A workout deleted: its sets cascade and leave their tombstones (the user is there).
    await db.query("delete from workout_sessions where id = $1", [session]);
    const tombstones = (u: string) => rows<{ t: string; pk: unknown }>("select table_name as t, pk from deleted_records where user_id = $1 order by 1", [u]);
    await db.asAdmin();
    expect(await tombstones(me)).toEqual([
      { t: "sets", pk: { id: set } },
      { t: "workout_sessions", pk: { id: session } },
    ]);
    // The account deleted: its rows cascade from auth.users and write none.
    await db.query("delete from deleted_records where user_id = $1", [me]);
    await db.query("delete from auth.users where id = $1", [me]);
    expect(await tombstones(me)).toEqual([]);
    expect(await rows("select * from body_weights where user_id = $1", [me])).toEqual([]);
    // The other account's rows and deletions are untouched.
    expect(await rows("select * from body_weights where user_id = $1", [other])).toHaveLength(1);
    await db.as(other);
    await db.query("delete from body_weights");
    await db.asAdmin();
    expect((await tombstones(other)).map((r) => r.t)).toEqual(["body_weights"]);
  });

  it("past the 90-day tombstone window the phone is told to download in full", async () => {
    const me = await signedIn();
    const w = await watermark();
    await db.query("delete from body_weights where id = $1", [await weight(60)]);
    const after = (await pull(w)).watermark;
    await db.asAdmin();
    await db.query("update deleted_records set deleted_at = now() - interval '91 days' where user_id = $1", [me]);
    await db.query("select prune_deleted_records($1)", [me]);
    await db.as(me);
    expect(await rows("select * from deleted_records")).toEqual([]);
    expect((await page(w)).full).toBe(true);
    expect((await page(after)).full).toBe(false);
    await expect(db.query("select prune_deleted_records($1)", [me])).rejects.toThrow("permission denied");
    await expect(db.query("select sync_track('public.body_weights')")).rejects.toThrow("permission denied");
  });
});

describe("optional child ids", () => {
  const ID = (n: number) => `00000000-0000-4000-8000-${String(n).padStart(12, "0")}`;

  async function oats(): Promise<string> {
    return (await one<{ id: string }>("insert into foods (name, kcal_100g, protein_100g, carbs_100g, fat_100g) values ('Oats', 380, 13, 60, 7) returning id")).id;
  }
  const stamps = async (table: string, where = "true") =>
    Object.fromEntries((await rows<{ id: string; x: string }>(`select id, change_xid as x from ${table} where ${where}`)).map((r) => [r.id, r.x]));

  it("food entry items: ids kept, only the missing one deleted, an unchanged one untouched", async () => {
    await signedIn();
    const f = await oats();
    const g = await oats();
    const entry = ID(100);
    const items = [{ id: ID(1), food_id: f, grams: 50 }, { id: ID(2), food_id: g, grams: 30 }, { id: ID(3), food_id: f, grams: 10 }];
    await db.query("select log_food_entry('2026-11-08', 'Breakfast', null, null, $1, $2)", [JSON.stringify(items), entry]);
    const before = await stamps("food_entry_items");
    expect(Object.keys(before).sort()).toEqual([ID(1), ID(2), ID(3)]);

    const w = await watermark();
    await db.query("select update_food_entry($1, 'Breakfast', $2)", [entry, JSON.stringify([items[0], { ...items[1], grams: 40 }])]);
    const after = await stamps("food_entry_items");
    expect(Object.keys(after).sort()).toEqual([ID(1), ID(2)]);
    expect(after[ID(1)]).toBe(before[ID(1)]);
    expect(after[ID(2)]).not.toBe(before[ID(2)]);
    const items2 = (await pull(w)).changes.filter((c) => c.t === "food_entry_items");
    expect(items2.map((c) => [c.k, c.d])).toEqual([
      [{ id: ID(2) }, false],
      [{ id: ID(3) }, true],
    ]);
  });

  it("without ids (the web app): delete + insert as before", async () => {
    await signedIn();
    const f = await oats();
    const entry = (await one<{ id: string }>("select log_food_entry('2026-11-08', 'Lunch', null, null, $1) as id", [JSON.stringify([{ food_id: f, grams: 80 }])])).id;
    const first = await rows<{ id: string }>("select id from food_entry_items");
    await db.query("select update_food_entry($1, 'Lunch', $2)", [entry, JSON.stringify([{ food_id: f, grams: 90 }])]);
    const second = await rows<{ id: string; grams: string }>("select id, grams from food_entry_items");
    expect(second).toHaveLength(1);
    expect(second[0].id).not.toBe(first[0].id);
    expect(second[0].grams).toBe("90.00");
    // A food that can't be read still refuses the whole log.
    await expect(
      db.query("select update_food_entry($1, 'Lunch', $2)", [entry, JSON.stringify([{ id: ID(9), food_id: ID(8), grams: 1 }])]),
    ).rejects.toThrow("no longer exists");
  });

  it("saved meals: a new meal takes the phone's id, items by id", async () => {
    await signedIn();
    const f = await oats();
    const meal = ID(200);
    await db.query("select save_meal($1, 'Porridge', $2)", [meal, JSON.stringify([{ id: ID(21), food_id: f, grams: 60 }, { id: ID(22), food_id: f, grams: 5 }])]);
    const before = await stamps("meal_items");
    await db.query("select save_meal($1, 'Porridge', $2)", [meal, JSON.stringify([{ id: ID(21), food_id: f, grams: 60 }])]);
    expect(await rows("select id, name from meals")).toEqual([{ id: meal, name: "Porridge" }]);
    expect(await stamps("meal_items")).toEqual({ [ID(21)]: before[ID(21)] });
    // The web's way: no ids, new meal from null.
    const web = (await one<{ id: string }>("select save_meal(null, 'Toast', $1) as id", [JSON.stringify([{ food_id: f, grams: 40 }])])).id;
    await db.query("select save_meal($1, 'Toast', $2)", [web, JSON.stringify([{ food_id: f, grams: 50 }])]);
    expect(await rows("select grams from meal_items where meal_id = $1", [web])).toEqual([{ grams: "50.00" }]);
  });

  it("session sets: by id, the unchanged ones untouched; without ids replaced", async () => {
    await signedIn();
    const ex = (await one<{ id: string }>("insert into exercises (name, muscle_group, equipment) values ('Squat', 'Quads', 'barbell') returning id")).id;
    const s = (await one<{ id: string }>("insert into workout_sessions default values returning id")).id;
    const set = (id: string | null, reps: number) => ({ ...(id ? { id } : {}), exercise_id: ex, position: 0, reps, weight_kg: 100, is_warmup: false, rir: 2 });
    await db.query("select save_session_sets($1, $2)", [s, JSON.stringify([set(ID(31), 5), set(ID(32), 5)])]);
    const before = await stamps("sets");
    await db.query("select save_session_sets($1, $2)", [s, JSON.stringify([set(ID(31), 5), set(ID(32), 6)])]);
    const after = await stamps("sets");
    expect(after[ID(31)]).toBe(before[ID(31)]);
    expect(after[ID(32)]).not.toBe(before[ID(32)]);
    await db.query("select save_session_sets($1, $2)", [s, JSON.stringify([set(null, 8)])]);
    const web = await rows<{ id: string; reps: number }>("select id, reps from sets");
    expect(web).toHaveLength(1);
    expect(web[0].reps).toBe(8);
    expect([ID(31), ID(32)]).not.toContain(web[0].id);
  });

  it("schedules, the No list row and an added template row take the given ids", async () => {
    await signedIn();
    const p = (await one<{ id: string }>("insert into intake_products (substance, name, unit) values ('supplement', 'Zinc', 'dose') returning id")).id;
    await db.query("select set_routine_schedule($1, null, 2, '2026-11-01', $2)", [p, ID(41)]);
    await db.query("select set_routine_schedule($1, null, 3.5, '2026-11-02', $2)", [p, ID(41)]);
    expect(await rows("select id, every_days::float as e from intake_routine_schedules")).toEqual([{ id: ID(41), e: 3.5 }]);
    await db.query("select set_routine_schedule($1, null, 2, '2026-11-03')", [p]); // the web's call
    const webSchedule = await rows<{ id: string }>("select id from intake_routine_schedules");
    expect(webSchedule).toHaveLength(1);
    expect(webSchedule[0].id).not.toBe(ID(41));
    await db.query("select set_routine_schedule($1, null, null, null, $2)", [p, ID(41)]);
    expect(await rows("select * from intake_routine_schedules")).toEqual([]);

    const f = await oats();
    await db.query("select save_food($1, $2, true, $3)", [f, JSON.stringify({ substance: "supplement" }), ID(42)]);
    expect(await rows("select id, routine from intake_routine_items")).toEqual([{ id: ID(42), routine: "none" }]);

    const tpl = (await one<{ id: string }>("insert into workout_templates (name) values ('Full Body') returning id")).id;
    const ex = (await one<{ id: string }>("insert into exercises (name, muscle_group, equipment) values ('Dip', 'Chest', 'bodyweight') returning id")).id;
    for (let i = 0; i < 2; i++) await db.query("select change_template_exercise($1, null, $2, $3)", [tpl, ex, ID(43)]);
    expect(await rows("select id from template_exercises")).toEqual([{ id: ID(43) }]);
  });
});
