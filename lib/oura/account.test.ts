import { describe, expect, it } from "vitest";
import { handle, type EdgeDeps } from "./edge";

// Delete all my data's server part: hidden if it removed someone else's
// account or files, or left the caller's behind. The real thing against
// local Supabase: supabase/tests/rls/delete-account.test.ts (npm run test:rls).

const A = "aaaaaaaa-0000-4000-8000-000000000001";
const B = "bbbbbbbb-0000-4000-8000-000000000002";

/** A stand-in for the service-role client: two accounts, their files (nested folders), a log of what ran. */
function world(opts: { failRemove?: boolean; failRemoveOnce?: boolean } = {}) {
  let failedOnce = false;
  const log: string[] = [];
  const users = new Set([A, B]);
  const files: Record<string, Set<string>> = {
    backups: new Set([`${A}/backup`, `${A}/before-update`, `${B}/backup`]),
    "progress-photos": new Set([`${A}/front/1.jpg`, `${A}/front/1_thumb.jpg`, `${A}/side/2.jpg`, `${B}/front/3.jpg`]),
  };
  const deletedRecords = new Set([A, B]);
  const none = { data: null, error: null };
  // Reads find nothing (no Oura tokens); deletes are logged.
  const query = (table: string) => {
    const read = { eq: () => read, maybeSingle: async () => none };
    return {
      select: () => read,
      delete: () => ({
        eq: async (_c: string, v: string) => {
          log.push(`delete ${table} ${v}`);
          if (table === "deleted_records") deletedRecords.delete(v);
          return none;
        },
      }),
    };
  };
  const admin = {
    auth: {
      getUser: async (token: string) => (users.has(token) ? { data: { user: { id: token } }, error: null } : { data: { user: null }, error: { message: "bad jwt" } }),
      admin: {
        deleteUser: async (id: string) => {
          log.push(`deleteUser ${id}`);
          users.delete(id);
          return { data: null, error: null };
        },
      },
    },
    from: query,
    storage: {
      from: (bucket: string) => ({
        list: async (folder: string) => {
          const names = new Map<string, boolean>();
          for (const p of files[bucket]) {
            if (!p.startsWith(`${folder}/`)) continue;
            const rest = p.slice(folder.length + 1).split("/");
            names.set(rest[0], rest.length > 1);
          }
          return { data: [...names].map(([name, isFolder]) => ({ name, id: isFolder ? null : name })), error: null };
        },
        remove: async (paths: string[]) => {
          if (opts.failRemove || (opts.failRemoveOnce && !failedOnce)) {
            failedOnce = true;
            return { data: null, error: { message: "storage down" } };
          }
          log.push(`remove ${bucket} ${paths.length}`);
          for (const p of paths) files[bucket].delete(p);
          return { data: [], error: null };
        },
      }),
    },
  };
  const deps: EdgeDeps = { admin: admin as unknown as EdgeDeps["admin"], callbackUrl: "https://x/functions/v1/oura/callback" };
  const call = (token?: string) =>
    handle(new Request("https://x.supabase.co/functions/v1/oura/delete-account", { method: "POST", headers: token ? { Authorization: `Bearer ${token}` } : {} }), deps);
  return { log, users, files, deletedRecords, call };
}

describe("delete-account", () => {
  it("removes only the caller's account, files in both buckets and leftover rows", async () => {
    const w = world();
    const res = await w.call(A);
    expect([res.status, await res.json()]).toEqual([200, { ok: true }]);
    expect([...w.users]).toEqual([B]);
    expect([...w.files.backups]).toEqual([`${B}/backup`]);
    expect([...w.files["progress-photos"]]).toEqual([`${B}/front/3.jpg`]);
    expect([...w.deletedRecords]).toEqual([B]);
    // Oura first, files and tombstones before the account (a retry can still sign in), the account last.
    expect(w.log).toEqual([
      `delete oura_tokens ${A}`,
      `delete oura_connection ${A}`,
      "remove backups 2",
      "remove progress-photos 3",
      `delete deleted_records ${A}`,
      `deleteUser ${A}`,
    ]);
  });

  it("refuses without a token or with a bad one, and deletes nothing", async () => {
    for (const token of [undefined, "not-a-token"]) {
      const w = world();
      const res = await w.call(token);
      expect(res.status).toBe(401);
      expect(w.log).toEqual([]);
      expect(w.users.size).toBe(2);
    }
  });

  it("finishes when a step fails once (retried)", async () => {
    const w = world({ failRemoveOnce: true });
    const res = await w.call(A);
    expect(res.status).toBe(200);
    expect(w.users.has(A)).toBe(false);
    expect([...w.files.backups]).toEqual([`${B}/backup`]);
  });

  it("keeps the account when its files can't be removed", async () => {
    const w = world({ failRemove: true });
    const res = await w.call(A);
    expect(res.status).toBe(500);
    expect(w.users.has(A)).toBe(true);
  });
});
