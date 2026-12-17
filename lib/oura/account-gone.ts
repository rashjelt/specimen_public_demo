/**
 * `POST account-gone`: did Delete all's server part finish? The phone asks
 * after a send was cut off and its sign-in renewal was then refused, which
 * happens both when the account is gone and when the session merely ended
 * (supabase-swift reports both the same way). The caller shows the access
 * token it sent with Delete all, usually expired by then, so Supabase Auth
 * can't check it: this route checks it itself, against the project's own
 * signing keys, and answers only about the account the token belongs to.
 *
 * Hosted Supabase signs ES256 with the keys in its JWKS (read 2026-12-06:
 * one EC key); only that is accepted, the key picked by `kid`, so a token
 * signed any other way (`none`, HS256 with the public key as its secret, a
 * key that isn't the project's) is refused. Web Crypto, in Deno and Node.
 */
import type { Admin } from "./connection.ts";
import { env } from "./env.ts";

/** An older token is refused: Delete all is asked about within minutes, and a token can't be reused forever. */
export const ACCOUNT_GONE_MAX_AGE_MS = 30 * 24 * 60 * 60 * 1000;
/** A token "issued" this far ahead of the server's clock still counts (clock drift between Auth and the function). */
const CLOCK_SKEW_MS = 5 * 60 * 1000;

/** One key of the JWKS, as far as an ES256 check reads it. */
export type Jwk = { kid?: string; kty?: string; crv?: string; x?: string; y?: string };

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function base64url(part: string): Uint8Array<ArrayBuffer> {
  const b64 = part.replace(/-/g, "+").replace(/_/g, "/");
  return Uint8Array.from(atob(b64.padEnd(Math.ceil(b64.length / 4) * 4, "=")), (c) => c.charCodeAt(0));
}

/**
 * The user id (`sub`) of a token this project signed: ES256 by the key its
 * `kid` names, audience `authenticated`, issued within 30 days. Expiry is
 * not checked (the token is expected to have expired). Null when refused.
 */
export async function verifiedSubject(jwt: string, keys: () => Promise<Jwk[]>, now = Date.now()): Promise<string | null> {
  const parts = jwt.split(".");
  if (parts.length !== 3) return null;
  const [h, p, s] = parts;
  let header: { alg?: unknown; kid?: unknown };
  let claims: { sub?: unknown; aud?: unknown; iat?: unknown };
  let signature: Uint8Array<ArrayBuffer>;
  try {
    header = JSON.parse(new TextDecoder().decode(base64url(h)));
    claims = JSON.parse(new TextDecoder().decode(base64url(p)));
    signature = base64url(s);
  } catch {
    return null;
  }
  if (header?.alg !== "ES256" || typeof header.kid !== "string") return null;
  // The keys are read only for a token worth checking.
  const jwk = (await keys()).find((k) => k.kid === header.kid);
  if (!jwk || jwk.kty !== "EC" || jwk.crv !== "P-256" || !jwk.x || !jwk.y) return null;
  // ES256's signature is r ‖ s, 32 bytes each: the form Web Crypto's ECDSA verifies.
  if (signature.length !== 64) return null;
  const key = await crypto.subtle.importKey("jwk", { kty: "EC", crv: "P-256", x: jwk.x, y: jwk.y }, { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"]);
  const signed = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, signature, new TextEncoder().encode(`${h}.${p}`));
  if (!signed || !claims || typeof claims !== "object") return null;

  const aud = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
  if (!aud.includes("authenticated")) return null;
  if (typeof claims.iat !== "number") return null;
  const issued = claims.iat * 1000;
  if (issued < now - ACCOUNT_GONE_MAX_AGE_MS || issued > now + CLOCK_SKEW_MS) return null;
  return typeof claims.sub === "string" && UUID.test(claims.sub) ? claims.sub : null;
}

/** The project's signing keys, from Supabase Auth's JWKS. Throws when it can't be read (a 500, never "gone"). */
export async function projectKeys(): Promise<Jwk[]> {
  const url = env("SUPABASE_URL");
  if (!url) throw new Error("SUPABASE_URL is not set");
  const res = await fetch(`${url}/auth/v1/.well-known/jwks.json`);
  if (!res.ok) throw new Error(`Couldn't read the signing keys (${res.status})`);
  const body = (await res.json()) as { keys?: unknown };
  return Array.isArray(body.keys) ? (body.keys as Jwk[]) : [];
}

/**
 * Whether the token's account is gone: `{ gone: true }` only when Auth
 * answers "user not found", `{ gone: false }` when it finds the user, null
 * when the token is refused (401). Any other answer throws (500), so a
 * passing failure never reads as "gone".
 */
export async function accountGone(admin: Admin, jwt: string | null, keys: () => Promise<Jwk[]> = projectKeys): Promise<{ gone: boolean } | null> {
  if (!jwt) return null;
  const userId = await verifiedSubject(jwt, keys);
  if (!userId) return null;
  const { data, error } = await admin.auth.admin.getUserById(userId);
  if (!error && data.user?.id === userId) return { gone: false };
  if (error && (error as { code?: string }).code === "user_not_found") return { gone: true };
  throw new Error(`Couldn't look up the account: ${error?.message ?? "no user and no error"}`);
}
