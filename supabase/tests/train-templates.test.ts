/**
 * Train's template functions and what a template change or delete leaves
 * of the workouts done from it, in PGlite (moved out of functions.test.ts
 * 2026-11-12). Each test signs in as its own new user.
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

/** Full Body with the given exercises; returns the template's id and a name → exercise id lookup. */
async function fullBody(names: string[]): Promise<{ tpl: string; ex: (name: string) => Promise<string> }> {
  const exercises = names.map((name) => ({
    name, muscle_group: "Quads", equipment: "barbell", is_dumbbell: false, increment_kg: 2.5, target_sets: 3, rep_low: 6, rep_high: 10,
  }));
  await db.query("select seed_full_body('Full Body', $1)", [JSON.stringify(exercises)]);
  const tpl = (await one<{ id: string }>("select id from workout_templates")).id;
  const ex = async (name: string) => (await one<{ id: string }>("select id from exercises where name = $1", [name])).id;
  return { tpl, ex };
}

const set = (exercise_id: string) => ({ exercise_id, position: 0, reps: 5, weight_kg: 100, is_warmup: false, rir: 2 });

describe("template functions", () => {
  it("seeds Full Body once, adds at the end, and moves by swapping", async () => {
    await signedIn();
    const exercises = ["Squat", "Bench press", "Row"].map((name) => ({
      name, muscle_group: "Quads", equipment: "barbell", is_dumbbell: false, increment_kg: 2.5, target_sets: 3, rep_low: 6, rep_high: 10,
    }));
    expect((await one<{ seed_full_body: boolean }>("select seed_full_body('Full Body', $1)", [JSON.stringify(exercises)])).seed_full_body).toBe(true);
    expect((await one<{ seed_full_body: boolean }>("select seed_full_body('Full Body', $1)", [JSON.stringify(exercises)])).seed_full_body).toBe(false);
    const order = async () =>
      (await rows<{ name: string }>("select e.name from template_exercises t join exercises e on e.id = t.exercise_id order by t.position")).map((r) => r.name);
    expect(await order()).toEqual(["Squat", "Bench press", "Row"]);

    const tpl = await one<{ id: string }>("select id from workout_templates");
    await db.query("select add_template_exercise($1, 'Curl', 'Biceps', null, 'dumbbell', true, 1, 3, 8, 12)", [tpl.id]);
    expect(await order()).toEqual(["Squat", "Bench press", "Row", "Curl"]);

    const row = await one<{ id: string }>("select t.id from template_exercises t join exercises e on e.id = t.exercise_id where e.name = 'Row'");
    await db.query("select move_template_exercise($1, -1)", [row.id]);
    expect(await order()).toEqual(["Squat", "Row", "Bench press", "Curl"]);
    const first = await one<{ id: string }>("select t.id from template_exercises t join exercises e on e.id = t.exercise_id where e.name = 'Squat'");
    await db.query("select move_template_exercise($1, -1)", [first.id]); // already first
    expect(await order()).toEqual(["Squat", "Row", "Bench press", "Curl"]);

    // A change made during a workout (change_template_exercise), each twice: a replay changes nothing.
    const ex = async (name: string) => (await one<{ id: string }>("select id from exercises where name = $1", [name])).id;
    const dip = (await one<{ id: string }>("insert into exercises (name, muscle_group, equipment) values ('Dip', 'Chest', 'bodyweight') returning id")).id;
    const twice = async (from: string | null, to: string | null) => {
      for (let i = 0; i < 2; i++) await db.query("select change_template_exercise($1, $2, $3)", [tpl.id, from, to]);
    };
    await twice(await ex("Row"), dip);
    expect(await order()).toEqual(["Squat", "Dip", "Bench press", "Curl"]);
    expect(await one("select target_sets, rep_low, rep_high from template_exercises where exercise_id = $1", [dip])).toEqual({
      target_sets: 3, rep_low: 6, rep_high: 10,
    });
    const row2 = await ex("Row");
    await twice(null, row2);
    expect(await order()).toEqual(["Squat", "Dip", "Bench press", "Curl", "Row"]);
    await twice(await ex("Curl"), row2); // Row is on it already: Curl just goes
    expect(await order()).toEqual(["Squat", "Dip", "Bench press", "Row"]);
    await twice(dip, null);
    expect(await order()).toEqual(["Squat", "Bench press", "Row"]);
  });

  it("never changes a past workout: its list, order and logged sets stay when the template changes", async () => {
    await signedIn();
    const { tpl, ex } = await fullBody(["Squat", "Bench press"]);
    const [squat, bench] = [await ex("Squat"), await ex("Bench press")];
    const dip = (await one<{ id: string }>("insert into exercises (name, muscle_group, equipment) values ('Dip', 'Chest', 'bodyweight') returning id")).id;

    // A past workout that followed the template (no list of its own), with logged sets.
    const past = (await one<{ id: string }>("insert into workout_sessions (template_id) values ($1) returning id", [tpl])).id;
    await db.query("select save_session_sets($1, $2)", [past, JSON.stringify([set(squat), set(bench)])]);

    // Today: Squat → Dip and update template; then Bench press off the template.
    await db.query("select change_template_exercise($1, $2, $3)", [tpl, squat, dip]);
    await db.query("select change_template_exercise($1, $2, null)", [tpl, bench]);

    expect((await one<{ exercise_ids: string[] }>("select exercise_ids from workout_sessions where id = $1", [past])).exercise_ids).toEqual([squat, bench]);
    expect(await rows("select exercise_id, reps from sets where session_id = $1 order by exercise_id = $2 desc", [past, squat])).toEqual([
      { exercise_id: squat, reps: 5 },
      { exercise_id: bench, reps: 5 },
    ]);
    expect(await rows("select name from exercises where id in ($1, $2) order by name", [squat, bench])).toEqual([{ name: "Bench press" }, { name: "Squat" }]);

    // A new workout starts from the template as it is now.
    const next = (await one<{ id: string; exercise_ids: string[] | null }>("insert into workout_sessions (template_id) values ($1) returning id, exercise_ids", [tpl]));
    expect(next.exercise_ids).toBeNull();
    expect((await rows<{ exercise_id: string }>("select exercise_id from template_exercises order by position")).map((r) => r.exercise_id)).toEqual([dip]);
  });

  // Specimen deletes a template with a plain delete (2026-11-12): the cascade's
  // freeze trigger must run before the workouts lose their template_id.
  it("a plain template delete leaves each workout done from it its exercise list and sets", async () => {
    await signedIn();
    const { tpl, ex } = await fullBody(["Squat", "Bench press", "Row"]);
    const [squat, bench, row] = [await ex("Squat"), await ex("Bench press"), await ex("Row")];
    // Two workouts that follow it (no list of their own), one with sets, and one with its own list.
    const following: string[] = [];
    for (let i = 0; i < 2; i++) {
      following.push((await one<{ id: string }>("insert into workout_sessions (template_id) values ($1) returning id", [tpl])).id);
    }
    await db.query("select save_session_sets($1, $2)", [following[0], JSON.stringify([set(squat)])]);
    const own = (await one<{ id: string }>("insert into workout_sessions (template_id, exercise_ids) values ($1, $2) returning id", [tpl, [row]])).id;

    await db.query("delete from workout_templates where id = $1", [tpl]);

    expect(await rows("select * from workout_templates")).toHaveLength(0);
    expect(await rows("select * from template_exercises")).toHaveLength(0);
    for (const id of following) {
      expect(await one("select template_id, exercise_ids from workout_sessions where id = $1", [id])).toEqual({
        template_id: null, exercise_ids: [squat, bench, row],
      });
    }
    expect(await one("select template_id, exercise_ids from workout_sessions where id = $1", [own])).toEqual({ template_id: null, exercise_ids: [row] });
    expect(await rows("select exercise_id, reps from sets where session_id = $1", [following[0]])).toEqual([{ exercise_id: squat, reps: 5 }]);
  });

  // Archive (Specimen, 2026-11-12): a plain patch of the flag; the template,
  // its exercises and the workouts' link all stay.
  it("archives and restores a template without touching its rows or workouts", async () => {
    await signedIn();
    const { tpl } = await fullBody(["Squat", "Bench press"]);
    const done = (await one<{ id: string }>("insert into workout_sessions (template_id) values ($1) returning id", [tpl])).id;
    expect((await one<{ archived: boolean }>("select archived from workout_templates where id = $1", [tpl])).archived).toBe(false);

    await db.query("update workout_templates set archived = true where id = $1", [tpl]);
    expect((await one<{ archived: boolean }>("select archived from workout_templates where id = $1", [tpl])).archived).toBe(true);
    expect(await rows("select id from template_exercises where template_id = $1", [tpl])).toHaveLength(2);
    expect(await one("select template_id, exercise_ids from workout_sessions where id = $1", [done])).toEqual({ template_id: tpl, exercise_ids: null });

    await db.query("update workout_templates set archived = false where id = $1", [tpl]);
    expect((await one<{ archived: boolean }>("select archived from workout_templates where id = $1", [tpl])).archived).toBe(false);
  });
});

// The exercise list (Specimen, 2026-11-12): new equipment values, and deleting
// an exercise only when it has no logged sets.
describe("exercise list", () => {
  it("takes an exercise with each new equipment value", async () => {
    await signedIn();
    for (const equipment of ["EZ bar", "Smith machine", "Kettlebell"]) {
      await db.query("insert into exercises (name, muscle_group, equipment, is_dumbbell) values ($1, 'Biceps', $2, false)", [
        `Curl (${equipment})`, equipment,
      ]);
    }
    expect((await rows<{ equipment: string }>("select equipment from exercises order by equipment")).map((r) => r.equipment)).toEqual([
      "EZ bar", "Kettlebell", "Smith machine",
    ]);
  });

  it("deletes an unused exercise off its template, freezing the workouts that follow it, and refuses one with sets", async () => {
    await signedIn();
    const { tpl, ex } = await fullBody(["Squat", "Bench press"]);
    const [squat, bench] = [await ex("Squat"), await ex("Bench press")];
    const following = (await one<{ id: string }>("insert into workout_sessions (template_id) values ($1) returning id", [tpl])).id;
    await db.query("select save_session_sets($1, $2)", [following, JSON.stringify([set(squat)])]);

    // Bench press has no sets: it goes, with its template row; the workout keeps its list.
    for (let i = 0; i < 2; i++) await db.query("select delete_exercise_if_unused($1)", [bench]); // a replay does nothing
    expect(await rows("select id from exercises where id = $1", [bench])).toHaveLength(0);
    expect((await rows<{ exercise_id: string }>("select exercise_id from template_exercises")).map((r) => r.exercise_id)).toEqual([squat]);
    expect((await one<{ exercise_ids: string[] }>("select exercise_ids from workout_sessions where id = $1", [following])).exercise_ids).toEqual([squat, bench]);

    // Squat has a set: refused, and nothing changes.
    await expect(db.query("select delete_exercise_if_unused($1)", [squat])).rejects.toThrow(/logged sets/);
    expect(await rows("select id from exercises where id = $1", [squat])).toHaveLength(1);
    expect(await rows("select exercise_id, reps from sets where session_id = $1", [following])).toEqual([{ exercise_id: squat, reps: 5 }]);
  });
});
