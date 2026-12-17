import { afterEach, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { handle, SERVER_ERROR, type EdgeDeps } from "./edge";

// `account-gone` answers whether an account is deleted from an expired
// token it checks itself: hidden if wrong, since a forged token could ask
// about any account and a "gone" said too early lets the phone report Delete
// all done while the account stays. Keys are made here (local Supabase signs
// HS256, only hosted signs ES256); the hosted check is the live one in
// docs/decisions.md.

const URL_ = "https://project.supabase.co";
const A = "00000000-0000-4000-8000-00000000000a";
const DAY = 86_400;
const now = () => Math.floor(Date.now() / 1000);

const b64url = (bytes: Uint8Array | string) =>
  Buffer.from(typeof bytes === "string" ? new TextEncoder().encode(bytes) : bytes).toString("base64url");

let project: CryptoKeyPair;
let stranger: CryptoKeyPair;
let publicJwk: JsonWebKey;

beforeAll(async () => {
  const pair = () => crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]) as Promise<CryptoKeyPair>;
  [project, stranger] = await Promise.all([pair(), pair()]);
  publicJwk = await crypto.subtle.exportKey("jwk", project.publicKey);
});

/** A token as Supabase Auth makes one, with any header and claims changed. */
async function token(o: { header?: Record<string, unknown>; claims?: Record<string, unknown>; key?: CryptoKey } = {}) {
  const header = { alg: "ES256", kid: "key-1", typ: "JWT", ...o.header };
  const claims = { sub: A, aud: "authenticated", role: "authenticated", iat: now() - 2 * 3600, exp: now() - 3600, ...o.claims };
  const input = `${b64url(JSON.stringify(header))}.${b64url(JSON.stringify(claims))}`;
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, o.key ?? project.privateKey, new TextEncoder().encode(input));
  return `${input}.${b64url(new Uint8Array(sig))}`;
}

/** The service-role client's user lookup, answering as told; records the ids asked about. */
function world(answer: "found" | "not found" | "error" | "throws") {
  const asked: string[] = [];
  const admin = {
    auth: {
      getUser: async () => ({ data: { user: null }, error: { message: "expired" } }),
      admin: {
        getUserById: async (id: string) => {
          asked.push(id);
          if (answer === "found") return { data: { user: { id } }, error: null };
          if (answer === "not found") return { data: { user: null }, error: { status: 404, code: "user_not_found", message: "User not found" } };
          if (answer === "error") return { data: { user: null }, error: { status: 500, code: "unexpected_failure", message: "db down" } };
          throw new Error("network");
        },
      },
    },
  };
  const deps: EdgeDeps = { admin: admin as unknown as EdgeDeps["admin"], callbackUrl: "" };
  const ask = (jwt?: string) =>
    handle(new Request(`${URL_}/functions/v1/oura/account-gone`, { method: "POST", headers: jwt ? { Authorization: `Bearer ${jwt}` } : {} }), deps);
  return { asked, ask };
}

let jwksCalls = 0;
beforeEach(() => {
  jwksCalls = 0;
  vi.stubEnv("SUPABASE_URL", URL_);
  vi.stubGlobal("fetch", async (url: string) => {
    if (url !== `${URL_}/auth/v1/.well-known/jwks.json`) throw new Error(`unexpected fetch ${url}`);
    jwksCalls++;
    return Response.json({ keys: [{ ...publicJwk, kid: "key-1", alg: "ES256", use: "sig", key_ops: ["verify"] }] });
  });
  vi.spyOn(console, "error").mockImplementation(() => {});
});
afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe("account-gone", () => {
  it("an expired token of an account that exists: not gone", async () => {
    const w = world("found");
    const res = await w.ask(await token());
    expect([res.status, await res.json()]).toEqual([200, { gone: false }]);
    expect(w.asked).toEqual([A]);
    expect(jwksCalls).toBe(1);
  });

  it("gone only when Auth says user not found", async () => {
    const w = world("not found");
    const res = await w.ask(await token());
    expect([res.status, await res.json()]).toEqual([200, { gone: true }]);
  });

  it("any other failure is a 500, never gone", async () => {
    for (const answer of ["error", "throws"] as const) {
      const res = await world(answer).ask(await token());
      expect([res.status, await res.json()], answer).toEqual([500, { error: SERVER_ERROR }]);
    }
    // The signing keys unreadable.
    vi.stubGlobal("fetch", async () => new Response("down", { status: 503 }));
    const res = await world("not found").ask(await token());
    expect([res.status, await res.json()]).toEqual([500, { error: SERVER_ERROR }]);
  });

  it("a 29-day-old token still counts", async () => {
    const res = await world("found").ask(await token({ claims: { iat: now() - 29 * DAY, exp: now() - 29 * DAY + 3600 } }));
    expect(res.status).toBe(200);
  });

  it("refuses every token this project didn't sign as an ES256 user token, asking Auth nothing", async () => {
    const valid = await token();
    const [h, p] = valid.split(".");
    const hmacKey = await crypto.subtle.importKey("raw", new TextEncoder().encode(JSON.stringify(publicJwk)), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
    const hs256Input = `${b64url(JSON.stringify({ alg: "HS256", kid: "key-1", typ: "JWT" }))}.${p}`;
    const hs256 = `${hs256Input}.${b64url(new Uint8Array(await crypto.subtle.sign("HMAC", hmacKey, new TextEncoder().encode(hs256Input))))}`;
    const cases: Record<string, string | undefined> = {
      "no token": undefined,
      "not a token": "not-a-token",
      "a bad signature": await token({ key: stranger.privateKey }),
      "a changed claim": `${h}.${b64url(JSON.stringify({ sub: "00000000-0000-4000-8000-00000000000b", aud: "authenticated", iat: now() }))}.${valid.split(".")[2]}`,
      "alg none": `${b64url(JSON.stringify({ alg: "none", kid: "key-1" }))}.${p}.`,
      "HS256 signed with the public key": hs256,
      "an unknown kid": await token({ header: { kid: "key-2" } }),
      "no kid": await token({ header: { kid: undefined } }),
      "a wrong aud": await token({ claims: { aud: "anon" } }),
      "no iat": await token({ claims: { iat: undefined } }),
      "31 days old": await token({ claims: { iat: now() - 31 * DAY, exp: now() - 31 * DAY + 3600 } }),
      "issued in the future": await token({ claims: { iat: now() + 3600 } }),
      "a sub that isn't a user id": await token({ claims: { sub: "service_role" } }),
    };
    for (const [name, jwt] of Object.entries(cases)) {
      const w = world("not found");
      const res = await w.ask(jwt);
      expect([res.status, await res.json()], name).toEqual([401, { error: "Not signed in" }]);
      expect(w.asked, name).toEqual([]);
    }
  });
});
