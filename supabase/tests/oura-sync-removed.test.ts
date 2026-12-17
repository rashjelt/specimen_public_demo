import { beforeAll, describe, expect, it } from "vitest";
import { migratedDb, type Db } from "./pglite";

// Local-first step 5: the phone fetches Oura itself, so the server's daily
// job, its secret and its address are gone after the migrations.

let db: Db;
beforeAll(async () => {
  db = await migratedDb();
});

describe("the server's daily Oura job", () => {
  it("is unscheduled, its secret and address gone", async () => {
    expect((await db.query("select jobname from cron.job")).rows).toEqual([]);
    expect((await db.query("select name from vault.secrets where name like 'oura_cron%'")).rows).toEqual([]);
    expect((await db.query("select 1 from pg_proc where proname = 'oura_cron_secret'")).rows).toEqual([]);
  });
});
