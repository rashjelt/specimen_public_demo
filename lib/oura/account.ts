/**
 * Delete all my data, the server's part (plan "Everything on the phone",
 * step 4): the caller's own account only, the user coming from their
 * Supabase token as in every route. Each step is retried here, and the
 * phone sends it again too, so the delete finishes. In this order, so a
 * retry after a failure can still sign in and finish the job: the Oura
 * connection (revoked at Oura, best effort, as Disconnect), the account's
 * files in both buckets, its tombstones in `deleted_records` (the one table
 * with a user_id and no cascade, holding the rows it deleted before), and
 * last the account itself. Its tables cascade, and the cascade writes no
 * tombstones (`sync_deleted` skips a row whose user is gone, migration
 * 20261206…_no_tombstones_for_gone_users), so nothing is left to clean after
 * the account is gone and a failure can't strand anything.
 */
import { ok } from "../errors.ts";
import { disconnect, type Admin } from "./connection.ts";

/** The buckets with a folder per account, `<user id>/…`. */
export const ACCOUNT_BUCKETS = ["backups", "progress-photos"] as const;

/** Storage lists one folder level at a time, in pages. */
const PAGE = 1000;

/** Every file path under `folder` in a bucket, folders opened. */
export async function filesUnder(admin: Admin, bucket: string, folder: string): Promise<string[]> {
  const out: string[] = [];
  for (let offset = 0; ; offset += PAGE) {
    const { data, error } = await admin.storage.from(bucket).list(folder, { limit: PAGE, offset });
    if (error) throw new Error(`Couldn't list ${bucket}: ${error.message}`);
    for (const o of data) {
      const path = `${folder}/${o.name}`;
      // A folder has no id (Storage lists it as a prefix).
      if (o.id === null) out.push(...(await filesUnder(admin, bucket, path)));
      else out.push(path);
    }
    if (data.length < PAGE) return out;
  }
}

/** Each step tried 3 times, waiting a little longer each time, so a passing hiccup doesn't stop the delete halfway. */
export async function retried<T>(step: () => Promise<T>, tries = 3, waitMs = 250): Promise<T> {
  for (let attempt = 1; ; attempt++) {
    try {
      return await step();
    } catch (e) {
      if (attempt >= tries) throw e;
      await new Promise((resolve) => setTimeout(resolve, waitMs * attempt));
    }
  }
}

export async function deleteAccount(admin: Admin, userId: string): Promise<void> {
  await retried(() => disconnect(admin, userId));
  for (const bucket of ACCOUNT_BUCKETS) {
    const paths = await retried(() => filesUnder(admin, bucket, userId));
    for (let i = 0; i < paths.length; i += PAGE) {
      await retried(async () => {
        const { error } = await admin.storage.from(bucket).remove(paths.slice(i, i + PAGE));
        if (error) throw new Error(`Couldn't remove files in ${bucket}: ${error.message}`);
      });
    }
  }
  await retried(async () => ok(await admin.from("deleted_records").delete().eq("user_id", userId)));
  await retried(async () => {
    const { error } = await admin.auth.admin.deleteUser(userId);
    // 404: already gone (a request the phone sent again finished it first).
    if (error && (error as { status?: number }).status !== 404) throw new Error(`Couldn't delete the account: ${error.message}`);
  });
}
