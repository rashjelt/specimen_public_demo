/**
 * Two users on local Supabase (real Auth, PostgREST and Storage): user B
 * can't read, change or remove user A's rows or files, nor add rows under
 * A's id; A can do what each table allows. Fails when a public table has
 * RLS off, or a table or bucket has no fixture. The cloud backup's own
 * steps (local-first plan step 2) at the end: the hidden copy, and a failed
 * upload leaving the old file. Runs with
 * `npm run test:rls` (check.sh runs it when migrations change); not in
 * `npm test`, which has no Supabase.
 */
import { randomUUID } from "node:crypto";
import { afterAll, beforeAll, describe, expect, test } from "vitest";
import type { SupabaseClient } from "@supabase/supabase-js";
import { BUCKETS, FIXTURES, type Fixture, type Ids } from "./fixtures";
import { client, local, sql } from "./local";

const l = local();
const admin = client(l, l.serviceKey);
type User = { id: string; db: SupabaseClient; token: string };
let A: User;
let B: User;

const ids: Ids = {};
for (const f of FIXTURES) for (const n of [1, 2]) ids[`${f.table}#${n}`] = randomUUID();

async function signedIn(tag: string): Promise<User> {
  const email = `rls-${tag}-${randomUUID()}@example.test`;
  const password = randomUUID();
  const made = await admin.auth.admin.createUser({ email, password, email_confirm: true });
  if (made.error) throw made.error;
  const signIn = await client(l, l.anonKey).auth.signInWithPassword({ email, password });
  if (signIn.error) throw signIn.error;
  const token = signIn.data.session.access_token;
  return { id: made.data.user.id, db: client(l, l.anonKey, token), token };
}

beforeAll(async () => {
  [A, B] = await Promise.all([signedIn("a"), signedIn("b")]);
});

afterAll(async () => {
  for (const b of BUCKETS) {
    const { data } = await admin.storage.from(b.id).list(A?.id ?? "-");
    if (data?.length) await admin.storage.from(b.id).remove(data.map((o) => `${A.id}/${o.name}`));
  }
  // Their rows go with them (user_id references auth.users on delete
  // cascade), except deleted_records, which has no such reference and gets
  // a row for each cascaded delete.
  for (const u of [A, B]) {
    if (!u) continue;
    await admin.auth.admin.deleteUser(u.id);
    await admin.from("deleted_records").delete().eq("user_id", u.id);
  }
});

/** A's row 1, its key columns only. */
function keyOf(f: Fixture): Record<string, unknown> {
  const row = f.row(A.id, 1, ids);
  return Object.fromEntries(f.key.map((k) => [k, row[k]]));
}

/** Refused: an error, or nothing matched. */
function refused(res: { error: unknown; data: unknown }): boolean {
  return res.error !== null || !Array.isArray(res.data) || res.data.length === 0;
}

/** What the service role sees of A's row 1: its user_id, or null when gone. */
async function ownerNow(f: Fixture): Promise<string | null> {
  const { data, error } = await admin.from(f.table).select("user_id").match(keyOf(f));
  if (error) throw error;
  return data.length ? (data[0] as { user_id: string }).user_id : null;
}

describe("the database", () => {
  test("every public table has RLS on", () => {
    const off = sql(l, "select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r', 'p') and not c.relrowsecurity order by 1");
    expect(off.map((r) => r[0])).toEqual([]);
  });

  test("every public table and storage bucket has a fixture, and every bucket is private", () => {
    const tables = sql(l, "select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r', 'p') order by 1").map((r) => r[0]);
    expect(tables).toEqual(FIXTURES.map((f) => f.table).sort());
    const buckets = sql(l, "select id, public from storage.buckets order by 1");
    expect(buckets).toEqual(BUCKETS.map((b) => [b.id, "f"]).sort());
  });
});

// In foreign-key order: A's rows, then what A and B may do with them.
describe.each(FIXTURES)("$table", (f) => {
  test("A's row; B can't read, add under A's id or change it; A only as allowed", async () => {
    const own = f.owner;
    if (own.includes("insert")) {
      const res = await A.db.from(f.table).insert(f.row(A.id, 1, ids));
      expect(res.error, "A adds their own row").toBeNull();
    } else {
      const res = await A.db.from(f.table).insert(f.row(A.id, 2, ids));
      expect(res.error?.code, "A can't add here").toBe("42501");
      const seeded = await admin.from(f.table).insert(f.row(A.id, 1, ids));
      expect(seeded.error, "the service role adds A's row").toBeNull();
    }

    expect(refused(await B.db.from(f.table).select("*").eq("user_id", A.id)), "B can't read A's rows").toBe(true);

    const add = await B.db.from(f.table).insert(f.row(A.id, 2, ids));
    expect(add.error?.code, "B can't add a row with A's user_id").toBe("42501");

    expect(refused(await B.db.from(f.table).update({ user_id: B.id }).match(keyOf(f)).select()), "B can't change A's row").toBe(true);
    expect(await ownerNow(f), "A's row is unchanged").toBe(A.id);

    const read = await A.db.from(f.table).select("*").match(keyOf(f));
    expect(!refused(read), `A ${own.includes("select") ? "reads" : "can't read"} their row`).toBe(own.includes("select"));

    const change = await A.db.from(f.table).update({ user_id: A.id }).match(keyOf(f)).select();
    expect(!refused(change), `A ${own.includes("update") ? "changes" : "can't change"} their row`).toBe(own.includes("update"));
  });
});

// Children before parents.
describe.each([...FIXTURES].reverse())("$table removal", (f) => {
  test("B can't remove A's row; A only as allowed", async () => {
    expect(refused(await B.db.from(f.table).delete().match(keyOf(f)).select()), "B can't remove A's row").toBe(true);
    expect(await ownerNow(f), "A's row is still there").toBe(A.id);

    const may = f.owner.includes("delete");
    const gone = await A.db.from(f.table).delete().match(keyOf(f)).select();
    expect(!refused(gone), `A ${may ? "removes" : "can't remove"} their row`).toBe(may);
    expect(await ownerNow(f), may ? "A's row is gone" : "A's row is still there").toBe(may ? null : A.id);
  });
});

describe.each(BUCKETS)("bucket $id", (b) => {
  const bytes = new Uint8Array([0xff, 0xd8, 0xff, 0xd9]);
  const opts = { contentType: b.contentType };

  test("B can't read, list, add to, overwrite or remove A's files; A only as allowed", async () => {
    const path = `${A.id}/rls-test.jpg`;
    const mine = A.db.storage.from(b.id);
    const theirs = B.db.storage.from(b.id);
    const stillThere = async () => !(await admin.storage.from(b.id).download(path)).error;

    expect((await mine.upload(path, bytes, opts)).error, "A uploads into their folder").toBeNull();

    expect((await theirs.download(path)).error, "B can't download A's file").not.toBeNull();
    expect((await theirs.createSignedUrl(path, 60)).error, "B can't sign a URL for A's file").not.toBeNull();
    expect(refused(await theirs.list(A.id)), "B can't list A's folder").toBe(true);
    expect((await theirs.upload(`${A.id}/from-b.jpg`, bytes, opts)).error, "B can't upload into A's folder").not.toBeNull();
    expect((await theirs.update(path, bytes, opts)).error, "B can't overwrite A's file").not.toBeNull();
    expect(refused(await theirs.remove([path])), "B can't remove A's file").toBe(true);
    expect(await stillThere(), "A's file is still there").toBe(true);

    const reads = b.owner.includes("select");
    expect(!(await mine.download(path)).error, "A downloads their file").toBe(reads);
    expect(!(await mine.createSignedUrl(path, 60)).error, "A signs a URL for their file").toBe(reads);
    const listed = await mine.list(A.id);
    expect(listed.data?.some((o) => o.name === "rls-test.jpg") ?? false, "A lists their folder").toBe(reads);
    expect(!(await mine.update(path, bytes, opts)).error, "A overwrites their file").toBe(b.owner.includes("update"));

    const may = b.owner.includes("delete");
    expect(!refused(await mine.remove([path])), "A removes their file").toBe(may);
    expect(await stillThere(), may ? "A's file is gone" : "A's file is still there").toBe(!may);
  });
});

// The cloud backup as the phone does it (SupabaseRemote.cloudTransport).
describe("cloud backup", () => {
  const file = (u: User) => `${u.id}/backup`;
  const copy = (u: User) => `${u.id}/before-update`;
  const opts = { contentType: "application/octet-stream", upsert: true };
  const text = async (path: string) => {
    const { data, error } = await admin.storage.from("backups").download(path);
    return error ? null : await data.text();
  };

  test("A uploads over the one file and copies it to before-update; B can't copy A's", async () => {
    const mine = A.db.storage.from("backups");
    expect((await mine.upload(file(A), new Blob(["v1"]), opts)).error, "A's first backup").toBeNull();
    expect((await mine.upload(file(A), new Blob(["v2"]), opts)).error, "A's next backup, over it").toBeNull();
    expect(await text(file(A))).toBe("v2");

    const theirs = B.db.storage.from("backups");
    expect((await theirs.copy(file(A), copy(B))).error, "B can't copy A's backup into B's folder").not.toBeNull();
    expect((await theirs.copy(file(A), copy(A))).error, "B can't copy A's backup in A's folder").not.toBeNull();
    expect(await text(copy(A)), "no copy made").toBeNull();

    // The phone: the old copy removed, then Storage's copy (it doesn't overwrite).
    expect((await mine.copy(file(A), copy(A))).error, "A copies their backup").toBeNull();
    await mine.upload(file(A), new Blob(["v3"]), opts);
    expect((await mine.copy(file(A), copy(A))).error, "a copy over the old copy is refused").not.toBeNull();
    expect(refused(await mine.remove([copy(A)])), "A removes the old copy").toBe(false);
    expect((await mine.copy(file(A), copy(A))).error, "then copies again").toBeNull();
    expect(await text(copy(A))).toBe("v3");
  });

  test("an upload cut off part way leaves the old file", async () => {
    let sent = 0;
    const body = new ReadableStream<Uint8Array>({
      pull(c) {
        if (sent++ < 4) c.enqueue(new Uint8Array(64 * 1024).fill(0x41));
        else c.error(new Error("connection lost"));
      },
    });
    const cut = fetch(`${l.url}/storage/v1/object/backups/${file(A)}`, {
      method: "POST",
      headers: { apikey: l.anonKey, Authorization: `Bearer ${A.token}`, "Content-Type": "application/octet-stream", "x-upsert": "true" },
      body,
      duplex: "half",
    } as RequestInit);
    await expect(cut).rejects.toThrow();
    expect(await text(file(A)), "the last whole backup").toBe("v3");
  });
});
