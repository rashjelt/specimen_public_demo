/**
 * Delete all my data's server part (plan "Everything on the phone", step 4)
 * on local Supabase: the Oura function's `delete-account` route, run in
 * Node with the local service role, removes the caller's account, every row
 * in every table (one fixture row each) and their files in both buckets,
 * and leaves another account's untouched. Never the real project
 * (`local()` refuses any other host). `npm run test:rls`.
 */
import { randomUUID } from "node:crypto";
import { afterAll, beforeAll, expect, test } from "vitest";
import { handle } from "../../../lib/oura/edge";
import { BUCKETS, FIXTURES, type Ids } from "./fixtures";
import { client, local } from "./local";

const l = local();
const admin = client(l, l.serviceKey);
type User = { id: string; token: string; ids: Ids };
let A: User;
let B: User;

async function made(tag: string): Promise<User> {
  const email = `delete-${tag}-${randomUUID()}@example.test`;
  const password = randomUUID();
  const user = await admin.auth.admin.createUser({ email, password, email_confirm: true });
  if (user.error) throw user.error;
  const signIn = await client(l, l.anonKey).auth.signInWithPassword({ email, password });
  if (signIn.error) throw signIn.error;
  const ids: Ids = {};
  for (const f of FIXTURES) ids[`${f.table}#1`] = randomUUID();
  return { id: user.data.user.id, token: signIn.data.session.access_token, ids };
}

/** One row in every table (foreign-key order) and files in both buckets, a photo in a pose folder. */
async function fill(u: User) {
  for (const f of FIXTURES) {
    const { error } = await admin.from(f.table).insert(f.row(u.id, 1, u.ids));
    if (error) throw new Error(`${f.table}: ${error.message}`);
  }
  const bytes = new Uint8Array([0xff, 0xd8, 0xff, 0xd9]);
  for (const path of [`${u.id}/backup`, `${u.id}/before-update`]) {
    const { error } = await admin.storage.from("backups").upload(path, bytes, { contentType: "application/octet-stream" });
    if (error) throw error;
  }
  for (const path of [`${u.id}/front/1.jpg`, `${u.id}/front/1_thumb.jpg`, `${u.id}/side/2.jpg`]) {
    const { error } = await admin.storage.from("progress-photos").upload(path, bytes, { contentType: "image/jpeg" });
    if (error) throw error;
  }
}

/** How many rows of the user each table has, and their files per bucket. */
async function left(u: User) {
  const rows: Record<string, number> = {};
  for (const table of [...FIXTURES.map((f) => f.table), "deleted_records"]) {
    const { count, error } = await admin.from(table).select("*", { count: "exact", head: true }).eq("user_id", u.id);
    if (error) throw new Error(`${table}: ${error.message}`);
    if (count) rows[table] = count;
  }
  const files: Record<string, number> = {};
  for (const b of BUCKETS) {
    const top = await admin.storage.from(b.id).list(u.id);
    if (top.data?.length) files[b.id] = top.data.length;
  }
  const account = (await admin.auth.admin.getUserById(u.id)).data.user !== null;
  return { account, rows, files };
}

const deleteAccount = (token?: string) =>
  handle(new Request(`${l.url}/functions/v1/oura/delete-account`, { method: "POST", headers: token ? { Authorization: `Bearer ${token}` } : {} }), {
    admin: admin as never,
    callbackUrl: `${l.url}/functions/v1/oura/callback`,
  });

beforeAll(async () => {
  [A, B] = await Promise.all([made("a"), made("b")]);
  await fill(A);
  await fill(B);
});

afterAll(async () => {
  for (const u of [A, B]) {
    if (!u) continue;
    for (const b of BUCKETS) {
      for (const folder of [u.id, `${u.id}/front`, `${u.id}/side`]) {
        const { data } = await admin.storage.from(b.id).list(folder);
        const files = (data ?? []).filter((o) => o.id !== null).map((o) => `${folder}/${o.name}`);
        if (files.length) await admin.storage.from(b.id).remove(files);
      }
    }
    await admin.auth.admin.deleteUser(u.id);
    await admin.from("deleted_records").delete().eq("user_id", u.id);
  }
});

test("refuses without a token and deletes nothing", async () => {
  const res = await deleteAccount();
  expect(res.status).toBe(401);
  expect((await left(A)).account).toBe(true);
});

test("a cascade from a parent other than the account still writes its tombstones", async () => {
  // A's workout deleted: its set cascades, and both leave a tombstone (the user is there).
  const session = A.ids["workout_sessions#1"];
  const { error } = await admin.from("workout_sessions").delete().eq("id", session);
  if (error) throw error;
  // The fixtures' own deleted_records row (`rls_test_<id>`) left out.
  const { data } = await admin.from("deleted_records").select("table_name, pk").eq("user_id", A.id).in("table_name", ["sets", "workout_sessions"]).order("table_name");
  expect(data).toEqual([
    { table_name: "sets", pk: { id: A.ids["sets#1"] } },
    { table_name: "workout_sessions", pk: { id: session } },
  ]);
});

test("removes only the caller's account, rows, tombstones and files in both buckets", async () => {
  const before = await left(B);
  expect(before.files).toEqual({ backups: 2, "progress-photos": 2 });
  expect(Object.keys(before.rows).length).toBeGreaterThanOrEqual(FIXTURES.length);
  // The fixtures' row and the workout's two.
  expect((await left(A)).rows.deleted_records, "A's tombstones from before").toBe(3);

  const res = await deleteAccount(A.token);
  expect([res.status, await res.json()]).toEqual([200, { ok: true }]);

  // No tombstones either: the old ones deleted before the account, the cascade writing none.
  expect(await left(A)).toEqual({ account: false, rows: {}, files: {} });
  expect(await left(B), "the other account is untouched").toEqual(before);
});
