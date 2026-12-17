/**
 * Starting Oura's OAuth flow (authorization code + PKCE S256) — SERVER ONLY.
 * Used by the Edge Function `oura` (`lib/oura/edge.ts`). Web Crypto only,
 * so it runs in Node (Vitest) and Deno alike.
 */
import { OURA_AUTHORIZE_URL, OURA_SCOPES, ouraConfig, type Admin } from "./connection.ts";
import { APP_STATE_PREFIX } from "./app-flow.ts";

/** Bytes as base64url without padding. */
export function b64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

const random = (n: number) => crypto.getRandomValues(new Uint8Array(n));

/** Remembering the attempt failed (the message is the database's). */
export class OuraStartError extends Error {}

/**
 * Remember a new attempt for `userId` and return Oura's authorize URL.
 * `redirectUri` is the callback Oura sends the browser to (it must be listed
 * in Oura's developer portal); `fromApp` marks the state so the callback
 * returns to the app. Throws when Oura isn't configured (ouraConfig) or the
 * insert fails (OuraStartError).
 */
export async function startOuraAuthorization(admin: Admin, userId: string, redirectUri: string, fromApp: boolean): Promise<URL> {
  const { clientId } = ouraConfig();
  const state = (fromApp ? APP_STATE_PREFIX : "") + b64url(random(32));
  const verifier = b64url(random(48));
  const challenge = b64url(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier))));

  // Drop stale attempts, then remember this one.
  await admin
    .from("oura_oauth_states")
    .delete()
    .lt("created_at", new Date(Date.now() - 10 * 60_000).toISOString());
  const { error } = await admin
    .from("oura_oauth_states")
    .insert({ state, user_id: userId, code_verifier: verifier, redirect_uri: redirectUri });
  if (error) throw new OuraStartError(error.message);

  const url = new URL(OURA_AUTHORIZE_URL);
  url.search = new URLSearchParams({
    response_type: "code",
    client_id: clientId,
    redirect_uri: redirectUri,
    scope: OURA_SCOPES,
    state,
    code_challenge: challenge,
    code_challenge_method: "S256",
  }).toString();
  return url;
}
