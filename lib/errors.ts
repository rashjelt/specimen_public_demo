/**
 * Supabase errors in the Oura function: every read and write throws its
 * error, keeping the code, so a failure is never taken as saved.
 */

/** A Supabase/PostgREST error, keeping its code (SQLSTATE or PGRSTxxx; empty when the request never got an answer). */
export class DbError extends Error {
  override readonly name = "DbError";
  constructor(
    message: string,
    readonly code: string,
  ) {
    super(message);
  }
}

type SupabaseError = { message: string; code?: string | null };

const dbError = (e: SupabaseError) => new DbError(e.message, e.code ?? "");

/** The data of a Supabase response; throws its error. Every read and write goes through this. */
export function must<T>(res: { data: T; error: SupabaseError | null }): T {
  if (res.error) throw dbError(res.error);
  return res.data;
}

/** Throws a Supabase response's error, if any (writes without data). */
export function ok(res: { error: SupabaseError | null }): void {
  if (res.error) throw dbError(res.error);
}
