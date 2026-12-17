/**
 * The Oura connection — SERVER ONLY (the service-role client and the OAuth
 * client secret): the sign-in, the stored tokens (encrypted,
 * `token-crypto.ts`) and a fresh access token. OAuth details from
 * cloud.ouraring.com/docs/authentication: form-encoded token requests,
 * refresh tokens are single-use. Runs in the Edge Function `oura` (Deno) and
 * under Vitest, so every import is relative with its `.ts` extension.
 */
import type { SupabaseClient } from "@supabase/supabase-js";
import { must, ok } from "../errors.ts";
import type { Database } from "../../supabase/database.types.ts";
import { getAccessToken, OuraReconnectNeeded, type TokenSet, type TokenStore } from "./tokens.ts";
import { env } from "./env.ts";
import { decryptToken, encryptToken, isEncrypted, tokenKey } from "./token-crypto.ts";

/** The service-role client (bypasses RLS). */
export type Admin = SupabaseClient<Database>;

export const OURA_AUTHORIZE_URL = "https://cloud.ouraring.com/oauth/authorize";
const TOKEN_URL = "https://api.ouraring.com/oauth/token";
const REVOKE_URL = "https://api.ouraring.com/oauth/revoke";
/** "daily" = sleep, readiness and activity summaries; "heartrate" for HR
 *  data; "workout" = workout summaries (fallback when the Watch isn't worn).
 *  Phase 14 (keep everything): personal, tag, session, spo2 and heart_health
 *  too, the scopes in Oura's API spec 1.42 (not email). */
export const OURA_SCOPES = "personal daily heartrate workout tag session spo2 heart_health";

/**
 * The scopes Oura granted, without its "extapi:" prefix (Oura answers
 * "extapi:daily extapi:heartrate"). Pure.
 */
export function grantedScopes(scope: string | null): Set<string> {
  return new Set((scope ?? "").split(/\s+/).filter(Boolean).map((s) => s.replace(/^extapi:/, "")));
}

/** The scopes the app asks for that Oura didn't grant (Settings says which). Pure. */
export function missingScopes(scope: string | null): string[] {
  const granted = grantedScopes(scope);
  return OURA_SCOPES.split(" ").filter((s) => !granted.has(s));
}

export function ouraConfig() {
  const clientId = env("OURA_CLIENT_ID");
  const clientSecret = env("OURA_CLIENT_SECRET");
  if (!clientId || !clientSecret) throw new Error("OURA_CLIENT_ID / OURA_CLIENT_SECRET are not set");
  return { clientId, clientSecret };
}

async function tokenRequest(params: Record<string, string>): Promise<TokenSet & { scope: string | null }> {
  const { clientId, clientSecret } = ouraConfig();
  const res = await fetch(TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ ...params, client_id: clientId, client_secret: clientSecret }),
  });
  const body = (await res.json().catch(() => ({}))) as Record<string, unknown>;
  if (!res.ok || typeof body.access_token !== "string" || typeof body.refresh_token !== "string") {
    const err = String(body.error ?? res.status);
    if (err === "invalid_grant" || res.status === 400 || res.status === 401) throw new OuraReconnectNeeded(err);
    throw new Error(`Oura token request failed (${err})`);
  }
  return {
    accessToken: body.access_token,
    refreshToken: body.refresh_token,
    expiresAt: Date.now() + Number(body.expires_in ?? 86_400) * 1000,
    scope: typeof body.scope === "string" ? body.scope : null,
  };
}

export function exchangeCode(code: string, codeVerifier: string, redirectUri: string) {
  return tokenRequest({ grant_type: "authorization_code", code, code_verifier: codeVerifier, redirect_uri: redirectUri });
}

/** The two token columns, encrypted for this user (`token-crypto.ts`). */
async function sealTokens(userId: string, t: { accessToken: string; refreshToken: string }) {
  const key = await tokenKey();
  return {
    access_token: await encryptToken(key, t.accessToken, userId, "access_token"),
    refresh_token: await encryptToken(key, t.refreshToken, userId, "refresh_token"),
  };
}

type StoredTokens = { access_token: string; refresh_token: string; expires_at: string };

/**
 * Postgres-backed TokenStore: single UPDATE statements are atomic. Tokens
 * are stored encrypted; a row saved before encryption is encrypted the
 * first time it's read. Each encryption has a fresh IV, so the refresh
 * compare-and-swap compares the stored text this store last read, not the
 * plain token.
 */
export function dbTokenStore(admin: Admin, userId: string): TokenStore {
  /** Plain refresh token → the text stored for it, as last read. */
  const storedRefresh = new Map<string, string>();
  const toSet = async (r: StoredTokens): Promise<TokenSet> => {
    const key = await tokenKey();
    const refreshToken = await decryptToken(key, r.refresh_token, userId, "refresh_token");
    storedRefresh.set(refreshToken, r.refresh_token);
    return { accessToken: await decryptToken(key, r.access_token, userId, "access_token"), refreshToken, expiresAt: Date.parse(r.expires_at) };
  };
  return {
    async read() {
      // A database error must not read as "not connected" (review 2026-11-02, L4).
      const data = must(
        await admin.from("oura_tokens").select("access_token, refresh_token, expires_at").eq("user_id", userId).maybeSingle(),
      );
      if (!data) return null;
      const set = await toSet(data);
      if (!isEncrypted(data.access_token) || !isEncrypted(data.refresh_token)) {
        // Saved before encryption: encrypt it now, unless a refresh holds the lease or changed it
        // meanwhile (its swap compares the text it claimed); a later read does it then.
        const sealed = await sealTokens(userId, set);
        const done = must(
          await admin
            .from("oura_tokens")
            .update(sealed)
            .eq("user_id", userId)
            .eq("refresh_token", data.refresh_token)
            .or(`refreshing_until.is.null,refreshing_until.lt."${new Date().toISOString()}"`)
            .select("user_id"),
        );
        if (done?.length === 1) storedRefresh.set(set.refreshToken, sealed.refresh_token);
      }
      return set;
    },
    async claim(now, leaseMs) {
      const { data, error } = await admin
        .from("oura_tokens")
        .update({ refreshing_until: new Date(now + leaseMs).toISOString() })
        .eq("user_id", userId)
        .or(`refreshing_until.is.null,refreshing_until.lt."${new Date(now).toISOString()}"`)
        .select("access_token, refresh_token, expires_at");
      if (error) throw new Error(error.message);
      return data && data.length === 1 ? await toSet(data[0]) : null;
    },
    async save(next, oldRefresh) {
      const { data, error } = await admin
        .from("oura_tokens")
        .update({
          ...(await sealTokens(userId, next)),
          expires_at: new Date(next.expiresAt).toISOString(),
          refreshing_until: null,
          updated_at: new Date().toISOString(),
        })
        .eq("user_id", userId)
        .eq("refresh_token", storedRefresh.get(oldRefresh) ?? oldRefresh)
        .select("user_id");
      if (error) throw new Error(error.message);
      return (data?.length ?? 0) === 1;
    },
    async release() {
      ok(await admin.from("oura_tokens").update({ refreshing_until: null }).eq("user_id", userId));
    },
  };
}

export async function saveConnection(admin: Admin, userId: string, t: TokenSet & { scope: string | null }) {
  const now = new Date().toISOString();
  const a = await admin.from("oura_tokens").upsert({
    user_id: userId,
    ...(await sealTokens(userId, t)),
    expires_at: new Date(t.expiresAt).toISOString(),
    scope: t.scope,
    refreshing_until: null,
    updated_at: now,
  });
  if (a.error) throw new Error(a.error.message);
  const b = await admin
    .from("oura_connection")
    .upsert({ user_id: userId, connected_at: now, last_error: null });
  if (b.error) throw new Error(b.error.message);
}

export async function disconnect(admin: Admin, userId: string) {
  // Revoking at Oura is best effort (a missing or changed key included); the stored tokens are deleted either way.
  const t = await dbTokenStore(admin, userId).read().catch(() => null);
  if (t) await fetch(`${REVOKE_URL}?access_token=${encodeURIComponent(t.accessToken)}`).catch(() => {});
  // Both deletes checked, tokens first: a failure throws (the route answers 500, delete-account's
  // `retried` tries again) instead of "ok" with the row coming back at the phone's next open.
  ok(await admin.from("oura_tokens").delete().eq("user_id", userId));
  ok(await admin.from("oura_connection").delete().eq("user_id", userId));
}

/** The caller's Oura access token, refreshed first when it expires within 5 minutes (`getAccessToken`). */
export function ouraAccessToken(admin: Admin, userId: string): Promise<string> {
  return getAccessToken(dbTokenStore(admin, userId), (rt) => tokenRequest({ grant_type: "refresh_token", refresh_token: rt }));
}
