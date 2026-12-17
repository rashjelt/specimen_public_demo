/**
 * Local Supabase for the two-user RLS test: its URL and keys, a client per
 * role, and SQL on the local database container. Refuses anything but a
 * local address, so the test never creates users on the real project.
 */
import { execFileSync } from "node:child_process";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";

export type Local = { url: string; anonKey: string; serviceKey: string; dbContainer: string };

const LOCAL_HOSTS = new Set(["127.0.0.1", "localhost", "[::1]"]);

/** Throws unless `url` is on this machine. */
export function assertLocal(url: string): void {
  const host = new URL(url).hostname;
  if (!LOCAL_HOSTS.has(host)) throw new Error(`RLS test refused: ${host} is not local Supabase`);
}

/** `supabase status -o env` as a map (KEY="value" lines). */
function status(): Record<string, string> {
  const out = execFileSync("npx", ["supabase", "status", "-o", "env"], { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });
  const env: Record<string, string> = {};
  for (const line of out.split("\n")) {
    const m = line.match(/^([A-Z_]+)="?(.*?)"?$/);
    if (m) env[m[1]] = m[2];
  }
  return env;
}

/** From RLS_SUPABASE_URL, RLS_ANON_KEY, RLS_SERVICE_KEY (check.sh sets them), else `supabase status`. */
export function local(): Local {
  const e = process.env;
  const s = e.RLS_SUPABASE_URL ? {} : status();
  const url = e.RLS_SUPABASE_URL ?? s.API_URL;
  const anonKey = e.RLS_ANON_KEY ?? s.ANON_KEY;
  const serviceKey = e.RLS_SERVICE_KEY ?? s.SERVICE_ROLE_KEY;
  if (!url || !anonKey || !serviceKey) throw new Error("RLS test: local Supabase isn't running (npx supabase start)");
  assertLocal(url);
  return { url, anonKey, serviceKey, dbContainer: e.RLS_DB_CONTAINER ?? "supabase_db_health-app" };
}

export function client(l: Local, key: string, token?: string): SupabaseClient {
  return createClient(l.url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: token ? { headers: { Authorization: `Bearer ${token}` } } : undefined,
  });
}

/** One SQL query on the local database, as rows of tab-separated fields. */
export function sql(l: Local, query: string): string[][] {
  const out = execFileSync("docker", ["exec", l.dbContainer, "psql", "-U", "postgres", "-At", "-F", "\t", "-c", query], {
    encoding: "utf8",
    stdio: ["ignore", "pipe", "pipe"],
  });
  return out.split("\n").filter(Boolean).map((line) => line.split("\t"));
}
