/**
 * The Supabase Edge Function `oura` (web removal step 3), as plain
 * TypeScript under Vitest; `supabase/functions/oura/index.ts` only hands it
 * Deno's client. Specimen calls it with its Supabase access token
 * (`Authorization: Bearer …`); the function runs with `verify_jwt = false`,
 * so every route checks its own caller:
 *
 *   POST connect     (token)  → { url }  Oura's authorize URL, state marked `app.`
 *   GET  callback    (OAuth state) Oura sends the browser here → specimen://oura?status=…
 *   GET  status      (token)  → { configured, connected, missingScopes }
 *   POST disconnect  (token)  → { ok: true }
 *   POST token       (token)  → { accessToken } the caller's own Oura access token,
 *                    refreshed first if it expires within 5 min; 404 { status: "not_connected" },
 *                    409 { status: "reconnect" } when Oura refuses the refresh
 *   POST delete-account (token) → { ok: true } Delete all my data's server part, the
 *                    caller's own account only (account.ts)
 *   POST account-gone (a token, expired is fine) → { gone } whether that token's own account
 *                    is deleted (account-gone.ts); 401 when the token isn't this project's
 *
 * An error is `{ error }` with a non-2xx status; a server failure says only
 * SERVER_ERROR, its detail goes to the function's log. The phone fetches Oura itself
 * with the token (local-first step 5), so the server fetches no Oura data and keeps
 * the sign-in; the archive it fetched before (`oura_documents`) stays until
 * local-first step 6 drops it.
 */
import { must } from "../errors.ts";
import { appRedirectUrl, isAppState, type AppOuraStatus } from "./app-flow.ts";
import { deleteAccount } from "./account.ts";
import { accountGone } from "./account-gone.ts";
import { startOuraAuthorization } from "./authorize.ts";
import { disconnect, exchangeCode, missingScopes, ouraAccessToken, saveConnection, type Admin } from "./connection.ts";
import { OuraNotConnected, OuraReconnectNeeded } from "./tokens.ts";
import { env } from "./env.ts";

export interface EdgeDeps {
  admin: Admin;
  /** This function's own callback address (listed in Oura's developer portal). */
  callbackUrl: string;
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const text = (body: string, status = 200) =>
  new Response(body, { status, headers: { "Content-Type": "text/plain; charset=utf-8" } });
const message = (e: unknown) => (e instanceof Error ? e.message : String(e));

/** All the caller sees of a server failure (it can carry database or Oura internals); the detail goes to the log. */
export const SERVER_ERROR = "Something went wrong on the server. Try again.";
const serverError = (where: string, e: unknown) => (console.error(`oura ${where}:`, message(e)), SERVER_ERROR);

/** The bearer token of a request, or null. */
export const bearer = (req: Request): string | null => req.headers.get("authorization")?.match(/^Bearer\s+(.+)$/i)?.[1] ?? null;

/** The last part of the path: `/oura/token` and `/functions/v1/oura/token` are both `token`. */
export const routeOf = (url: string) => new URL(url).pathname.replace(/\/+$/, "").split("/").pop() ?? "";

export async function handle(req: Request, deps: EdgeDeps): Promise<Response> {
  const route = `${req.method} ${routeOf(req.url)}`;
  try {
    if (route === "GET callback") return await callback(new URL(req.url).searchParams, deps);
    // Before the sign-in check: its token has usually expired, so Auth would refuse it.
    if (route === "POST account-gone") {
      const answer = await accountGone(deps.admin, bearer(req));
      return answer ? json(answer) : json({ error: "Not signed in" }, 401);
    }
    if (!["POST connect", "GET status", "POST disconnect", "POST token", "POST delete-account"].includes(route)) return json({ error: "Not found" }, 404);

    const userId = await signedIn(req, deps.admin);
    if (!userId) return json({ error: "Not signed in" }, 401);
    switch (route) {
      case "POST connect":
        return json({ url: (await startOuraAuthorization(deps.admin, userId, deps.callbackUrl, true)).toString() });
      case "GET status":
        return json(await status(deps.admin, userId));
      case "POST disconnect":
        await disconnect(deps.admin, userId);
        return json({ ok: true });
      case "POST token":
        return await token(deps.admin, userId);
      default:
        await deleteAccount(deps.admin, userId);
        return json({ ok: true });
    }
  } catch (e) {
    return json({ error: serverError(route, e) }, 500);
  }
}

/** The user the access token belongs to (Supabase Auth checks it), or null. */
async function signedIn(req: Request, admin: Admin): Promise<string | null> {
  const token = bearer(req);
  if (!token) return null;
  const { data, error } = await admin.auth.getUser(token);
  return error ? null : (data.user?.id ?? null);
}

async function status(admin: Admin, userId: string) {
  const configured = Boolean(env("OURA_CLIENT_ID") && env("OURA_CLIENT_SECRET"));
  const connected = must(await admin.from("oura_connection").select("user_id").eq("user_id", userId).maybeSingle()) !== null;
  const tokens = connected ? must(await admin.from("oura_tokens").select("scope").eq("user_id", userId).maybeSingle()) : null;
  return { configured, connected, missingScopes: connected ? missingScopes(tokens?.scope ?? null) : [] };
}

/**
 * The phone fetches Oura itself (plan "Everything on the phone", step 5)
 * with this token. Only ever the caller's own: the user comes from their
 * Supabase token, nothing in the request names one.
 */
async function token(admin: Admin, userId: string): Promise<Response> {
  try {
    return json({ accessToken: await ouraAccessToken(admin, userId) });
  } catch (e) {
    if (e instanceof OuraNotConnected) return json({ status: "not_connected", error: message(e) }, 404);
    if (e instanceof OuraReconnectNeeded) return json({ status: "reconnect", error: message(e) }, 409);
    throw e;
  }
}

/** Oura sends the browser here; the one-time `state` says who started it. */
async function callback(p: URLSearchParams, deps: EdgeDeps): Promise<Response> {
  const state = p.get("state");
  const code = p.get("code");
  // A state made by Specimen answers with a redirect to it; anything else gets plain text.
  const fromApp = isAppState(state);
  const toApp = (s: AppOuraStatus, m?: string) => new Response(null, { status: 302, headers: { Location: appRedirectUrl(s, m) } });
  const failed = (body: string, code: number) => (fromApp ? toApp("error", body) : text(`Oura not connected. ${body}`, code));
  if (p.get("error")) {
    const detail = p.get("error_description");
    return failed(
      `Oura said: ${p.get("error")}${detail ? ` (${detail})` : ""}. Check that Oura's developer portal lists the redirect address ${deps.callbackUrl} and that the daily and heartrate scopes are on.`,
      400,
    );
  }
  if (!state || !code) return failed("The link was incomplete. Try connecting again.", 400);

  const { data: pending, error } = await deps.admin
    .from("oura_oauth_states")
    .delete()
    .eq("state", state)
    .gt("created_at", new Date(Date.now() - 10 * 60_000).toISOString())
    .select("user_id, code_verifier, redirect_uri")
    .maybeSingle();
  if (error) return failed(serverError("callback state", error.message), 500);
  if (!pending) return failed("This link expired or was already used. Try connecting again.", 400);

  try {
    await saveConnection(deps.admin, pending.user_id, await exchangeCode(code, pending.code_verifier, pending.redirect_uri));
  } catch (e) {
    return failed(serverError("callback exchange", e), 500);
  }
  // The phone fetches its first days itself once it's back.
  if (fromApp) return toApp("connected");
  return text("Oura connected. You can close this page.");
}
