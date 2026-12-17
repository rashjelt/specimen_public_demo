/**
 * Test only: an in-memory stand-in for the service-role client, just the
 * query builder calls the Oura code makes, on plain arrays. Shared by
 * `token.test.ts` and `edge.test.ts`; never imported by the function.
 */
import type { Admin } from "./connection.ts";

export type Row = Record<string, unknown>;
/** An upsert's conflict columns per table, when not `user_id`. */
const KEYS: Record<string, string[]> = {};

/**
 * `tables` is changed in place; `users` maps a bearer token to its user id;
 * `failing` names writes that answer a database error, as "delete oura_connection".
 */
export function fakeAdmin(tables: Record<string, Row[]>, users: Record<string, string> = {}, failing: Set<string> = new Set()) {
  const from = (table: string) => {
    const rows = (tables[table] ??= []);
    let op: "select" | "update" | "upsert" | "delete" = "select";
    let patch: Row[] = [];
    let conflict = KEYS[table] ?? ["user_id"];
    let single = false;
    let limit = Infinity;
    const where: ((r: Row) => boolean)[] = [];
    const cmp = (a: unknown, b: unknown) => {
      const [x, y] = [Date.parse(String(a)), Date.parse(String(b))];
      return Number.isNaN(x) || Number.isNaN(y) ? String(a).localeCompare(String(b)) : x - y;
    };
    const run = () => {
      if (failing.has(`${op} ${table}`)) return { data: null, error: { message: `${table} is down` } };
      if (op === "upsert") {
        for (const p of patch) {
          const old = rows.find((r) => conflict.every((k) => r[k] === p[k]));
          if (old) Object.assign(old, p);
          else rows.push({ ...p });
        }
        return { data: null, error: null };
      }
      const hit = rows.filter((r) => where.every((w) => w(r))).slice(0, limit);
      if (op === "update") for (const r of hit) Object.assign(r, patch[0]);
      if (op === "delete") for (const r of hit) rows.splice(rows.indexOf(r), 1);
      const data = hit.map((r) => ({ ...r }));
      return { data: single ? (data[0] ?? null) : data, error: null };
    };
    const b = {
      select: () => b,
      update: (p: Row) => ((op = "update"), (patch = [p]), b),
      upsert: (p: Row | Row[], o?: { onConflict?: string }) => (
        (op = "upsert"), (patch = Array.isArray(p) ? p : [p]), o?.onConflict && (conflict = o.onConflict.split(",")), b
      ),
      delete: () => ((op = "delete"), b),
      eq: (c: string, v: unknown) => (where.push((r) => r[c] === v), b),
      in: (c: string, v: unknown[]) => (where.push((r) => v.includes(r[c])), b),
      gte: (c: string, v: unknown) => (where.push((r) => cmp(r[c], v) >= 0), b),
      gt: (c: string, v: unknown) => (where.push((r) => cmp(r[c], v) > 0), b),
      not: (c: string) => (where.push((r) => r[c] != null), b),
      // Only the lease form: `col.is.null,col.lt."<time>"`.
      or: (expr: string) => {
        const m = expr.match(/^(\w+)\.is\.null,\1\.lt\."(.+)"$/);
        if (!m) throw new Error(`fake or(): ${expr}`);
        return where.push((r) => r[m[1]] == null || cmp(r[m[1]], m[2]) < 0), b;
      },
      order: () => b,
      limit: (n: number) => ((limit = n), b),
      maybeSingle: () => ((single = true), b),
      then: (ok: (v: unknown) => unknown, bad: (e: unknown) => unknown) => Promise.resolve().then(run).then(ok, bad),
    };
    return b;
  };
  const auth = {
    getUser: async (jwt: string) =>
      users[jwt] ? { data: { user: { id: users[jwt] } }, error: null } : { data: { user: null }, error: { message: "bad jwt" } },
  };
  return { from, auth } as unknown as Admin;
}
