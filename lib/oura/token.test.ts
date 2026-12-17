import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { dbTokenStore, disconnect, ouraAccessToken, saveConnection, type Admin } from "./connection";
import { handle, type EdgeDeps } from "./edge";
import { fakeAdmin, type Row } from "./fake-admin";
import { ENCRYPTED_PREFIX } from "./token-crypto";

// Encrypted Oura tokens and the `token` action (plan "Everything on the
// phone", step 5), run through the real store and routes on an in-memory
// stand-in for the service-role client (fake-admin.ts).

const A = "00000000-0000-4000-8000-00000000000a";
const B = "00000000-0000-4000-8000-00000000000b";
const later = (ms: number) => new Date(Date.now() + ms).toISOString();
const plainRow = (expiresIn = 3_600_000): Row => ({
  user_id: A,
  access_token: "plain-access",
  refresh_token: "plain-refresh",
  expires_at: later(expiresIn),
  scope: "extapi:daily",
  refreshing_until: null,
});

/** Oura's token endpoint and API: records each call's URL, form and bearer. */
function ouraFake(lists: Record<string, Row[]> = {}) {
  const calls: { url: string; form?: URLSearchParams; bearer?: string | null }[] = [];
  vi.stubGlobal("fetch", async (input: string | URL, init?: RequestInit) => {
    const url = String(input);
    const headers = new Headers(init?.headers);
    if (url.startsWith("https://api.ouraring.com/oauth/token")) {
      const form = new URLSearchParams(String(init?.body));
      calls.push({ url, form });
      return Response.json({ access_token: `new-access-${calls.length}`, refresh_token: `new-refresh-${calls.length}`, expires_in: 86_400 });
    }
    calls.push({ url, bearer: headers.get("authorization") });
    const kind = new URL(url).pathname.split("/").pop()!;
    return Response.json({ data: lists[kind] ?? [], next_token: null });
  });
  return calls;
}

beforeEach(() => {
  vi.stubEnv("OURA_TOKEN_KEY", Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64"));
  vi.stubEnv("OURA_CLIENT_ID", "client");
  vi.stubEnv("OURA_CLIENT_SECRET", "secret");
});
afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

describe("Oura tokens encrypted", () => {
  it("a stored token is ciphertext, bound to its user and column", async () => {
    const tables: Record<string, Row[]> = {};
    const admin = fakeAdmin(tables);
    // Long tokens: random base64 ciphertext held "a1" by chance about 1 run in 30.
    const access = "access-token-plaintext";
    const refresh = "refresh-token-plaintext";
    await saveConnection(admin, A, { accessToken: access, refreshToken: refresh, expiresAt: Date.now() + 3_600_000, scope: null });
    const row = tables.oura_tokens[0];
    for (const col of ["access_token", "refresh_token"]) {
      expect(String(row[col]).startsWith(ENCRYPTED_PREFIX)).toBe(true);
      expect(String(row[col])).not.toContain(col === "access_token" ? access : refresh);
    }
    expect(await dbTokenStore(admin, A).read()).toMatchObject({ accessToken: access, refreshToken: refresh });
    // Copied to another account's row it doesn't open.
    tables.oura_tokens.push({ ...row, user_id: B });
    await expect(dbTokenStore(admin, B).read()).rejects.toThrow(/doesn't decrypt/);
    // Nor without the key.
    vi.stubEnv("OURA_TOKEN_KEY", "");
    await expect(dbTokenStore(admin, A).read()).rejects.toThrow(/OURA_TOKEN_KEY is not set/);
  });

  it("an old plain row is encrypted on its first read and still works", async () => {
    const tables = { oura_tokens: [plainRow()] };
    const admin = fakeAdmin(tables);
    expect(await dbTokenStore(admin, A).read()).toMatchObject({ accessToken: "plain-access", refreshToken: "plain-refresh" });
    const row = tables.oura_tokens[0];
    expect(String(row.access_token).startsWith(ENCRYPTED_PREFIX)).toBe(true);
    expect(String(row.refresh_token).startsWith(ENCRYPTED_PREFIX)).toBe(true);
    expect(row.scope).toBe("extapi:daily");
    const sealed = row.access_token;
    expect(await ouraAccessToken(admin, A)).toBe("plain-access");
    expect(row.access_token).toBe(sealed); // encrypted once, not on every read
  });

  it("a plain row under a refresh's lease is left for that refresh's swap", async () => {
    const tables: Record<string, Row[]> = { oura_tokens: [{ ...plainRow(), refreshing_until: later(30_000) }] };
    expect(await dbTokenStore(fakeAdmin(tables), A).read()).toMatchObject({ accessToken: "plain-access" });
    expect(tables.oura_tokens[0].refresh_token).toBe("plain-refresh");
  });

  it("disconnect deletes the tokens even when they don't decrypt", async () => {
    const tables: Record<string, Row[]> = { oura_connection: [{ user_id: A }] };
    const admin = fakeAdmin(tables);
    await saveConnection(admin, A, { accessToken: "a1", refreshToken: "r1", expiresAt: Date.now() + 3_600_000, scope: null });
    vi.stubEnv("OURA_TOKEN_KEY", "");
    await disconnect(admin, A);
    expect([tables.oura_tokens, tables.oura_connection]).toEqual([[], []]);
  });

  it("an expiring plain row: encrypted, refreshed with the plain token, the new pair stored encrypted", async () => {
    const calls = ouraFake();
    const tables = { oura_tokens: [plainRow(60_000)] };
    const admin = fakeAdmin(tables);
    expect(await ouraAccessToken(admin, A)).toBe("new-access-1");
    expect(calls).toHaveLength(1);
    expect(calls[0].form?.get("refresh_token")).toBe("plain-refresh");
    const row = tables.oura_tokens[0];
    expect(String(row.refresh_token).startsWith(ENCRYPTED_PREFIX)).toBe(true);
    expect(row.refreshing_until).toBeNull();
    // The next refresh sends the stored (encrypted) refresh token as Oura gave it.
    row.expires_at = later(60_000);
    expect(await ouraAccessToken(admin, A)).toBe("new-access-2");
    expect(calls[1].form?.get("refresh_token")).toBe("new-refresh-1");
  });
});

describe("the token action", () => {
  const deps = (admin: Admin): EdgeDeps => ({ admin, callbackUrl: "https://x/functions/v1/oura/callback" });
  const post = (admin: Admin, jwt?: string, body?: unknown) =>
    handle(
      new Request("https://x.supabase.co/functions/v1/oura/token", {
        method: "POST",
        headers: jwt ? { Authorization: `Bearer ${jwt}` } : {},
        body: body === undefined ? undefined : JSON.stringify(body),
      }),
      deps(admin),
    );

  it("gives the caller their own fresh token, never another account's", async () => {
    const admin = fakeAdmin({ oura_tokens: [plainRow()] }, { "jwt-a": A, "jwt-b": B });
    const own = await post(admin, "jwt-a");
    expect([own.status, await own.json()]).toEqual([200, { accessToken: "plain-access" }]);

    // B is signed in but has no Oura connection: A's token is never handed out, whatever the body says.
    const other = await post(admin, "jwt-b", { userId: A, user_id: A });
    expect(other.status).toBe(404);
    const body = await other.json();
    expect(body.status).toBe("not_connected");
    expect(JSON.stringify(body)).not.toContain("plain-access");

    for (const jwt of [undefined, "not-a-jwt"]) {
      const res = await post(admin, jwt);
      expect([res.status, await res.json()]).toEqual([401, { error: "Not signed in" }]);
    }
  });

  it("says reconnect when Oura refuses the refresh", async () => {
    vi.stubGlobal("fetch", async () => Response.json({ error: "invalid_grant" }, { status: 400 }));
    const admin = fakeAdmin({ oura_tokens: [plainRow(0)] }, { "jwt-a": A });
    const res = await post(admin, "jwt-a");
    expect(res.status).toBe(409);
    expect((await res.json()).status).toBe("reconnect");
  });
});
