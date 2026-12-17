/**
 * The database functions and RLS in a real Postgres (PGlite, in memory), so
 * `npm test` and CI check the SQL, not only the TypeScript around it
 * (review 2026-11-02, T2). Runs every migration in order on a small
 * stand-in for Supabase: the auth schema with `auth.uid()` from the
 * request's JWT subject, the storage tables the photo policies use, and
 * the anon/authenticated roles with Supabase's default grants.
 */
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { PGlite } from "@electric-sql/pglite";
import { pgcrypto } from "@electric-sql/pglite/contrib/pgcrypto";

const MIGRATIONS = join(import.meta.dirname, "..", "migrations");

const SUPABASE_STANDIN = `
  create role anon nologin;
  create role authenticated nologin;
  create role service_role nologin bypassrls;
  create schema auth;
  create table auth.users (id uuid primary key, email text);
  create function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  create schema storage;
  create table storage.buckets (
    id text primary key, name text, public boolean, file_size_limit bigint, allowed_mime_types text[]
  );
  create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text, name text);
  alter table storage.objects enable row level security;
  create function storage.foldername(name text) returns text[] language sql immutable as
    $$ select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1] $$;
  -- Vault and pg_cron, as far as the Oura job uses them (not in PGlite).
  create schema vault;
  create table vault.secrets (id uuid primary key default gen_random_uuid(), name text unique, description text, secret text);
  create view vault.decrypted_secrets as select id, name, description, secret as decrypted_secret from vault.secrets;
  create function vault.create_secret(new_secret text, new_name text, new_description text) returns uuid language sql as
    $$ insert into vault.secrets (name, description, secret) values (new_name, new_description, new_secret) returning id $$;
  create schema cron;
  create table cron.job (jobname text primary key, schedule text, command text);
  create function cron.schedule(job_name text, schedule text, command text) returns bigint language sql as
    $$ insert into cron.job values (job_name, schedule, command)
       on conflict (jobname) do update set schedule = excluded.schedule, command = excluded.command returning 1::bigint $$;
  create function cron.unschedule(job_name text) returns boolean language sql as
    $$ with gone as (delete from cron.job where jobname = job_name returning 1) select exists (select 1 from gone) $$;
`;

const GRANTS = `
  grant usage on schema public, auth, storage to anon, authenticated, service_role;
  alter default privileges in schema public grant execute on functions to anon, authenticated, service_role;
  grant execute on function auth.uid() to anon, authenticated, service_role;
`;

const TABLE_GRANTS = `
  grant all on all tables in schema public to anon, authenticated, service_role;
  grant all on all sequences in schema public to anon, authenticated, service_role;
`;

export type Db = PGlite & {
  /** Run as this signed-in user (RLS on), or as no one (anon) with null. */
  as(userId: string | null): Promise<void>;
  /** Back to the superuser (no RLS): for setup and checks. */
  asAdmin(): Promise<void>;
  /** A new user in auth.users. */
  user(): Promise<string>;
};

/** The SQL of one migration file, to run it by hand after `migratedDb(before)`. */
export function migration(file: string): string {
  return readFileSync(join(MIGRATIONS, file), "utf8");
}

/** A fresh database with every migration applied, or only those before the
 * file `before` (to test a data migration on rows written before it). */
export async function migratedDb(before?: string): Promise<Db> {
  const db = (await PGlite.create({ extensions: { pgcrypto } })) as unknown as Db;
  await db.exec(SUPABASE_STANDIN);
  // Supabase's default privileges: new functions are executable by these roles unless a migration revokes it.
  await db.exec(GRANTS);
  for (const file of readdirSync(MIGRATIONS).filter((f) => f.endsWith(".sql") && (!before || f < before)).sort()) {
    try {
      await db.exec(readFileSync(join(MIGRATIONS, file), "utf8"));
    } catch (e) {
      throw new Error(`${file}: ${e instanceof Error ? e.message : String(e)}`);
    }
  }
  // Tables as Supabase grants them (RLS decides the rows).
  await db.exec(TABLE_GRANTS);
  db.as = async (userId) => {
    await db.exec("reset role");
    await db.query("select set_config('request.jwt.claim.sub', $1, false)", [userId ?? ""]);
    await db.exec(userId ? "set role authenticated" : "set role anon");
  };
  db.asAdmin = async () => {
    await db.exec("reset role");
    await db.query("select set_config('request.jwt.claim.sub', '', false)");
  };
  db.user = async () => {
    const { rows } = await db.query<{ id: string }>("insert into auth.users (id) values (gen_random_uuid()) returning id");
    return rows[0].id;
  };
  return db;
}
