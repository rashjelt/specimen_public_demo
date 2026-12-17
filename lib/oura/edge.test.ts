import { afterEach, describe, expect, it, vi } from "vitest";
import { bearer, handle, routeOf, SERVER_ERROR, type EdgeDeps } from "./edge";
import { fakeAdmin, type Row } from "./fake-admin";

// The Edge Function runs with verify_jwt off (Oura's callback has no
// Supabase token), so these checks are the only thing between the internet
// and the Oura routes: hidden if wrong, hence tested.

/** Just enough of the service-role client for the routes that stop before the database. */
function deps(user: string | null = null): EdgeDeps {
  const admin = {
    auth: { getUser: async () => (user ? { data: { user: { id: user } }, error: null } : { data: { user: null }, error: { message: "bad jwt" } }) },
  };
  return { admin: admin as unknown as EdgeDeps["admin"], callbackUrl: "https://x.supabase.co/functions/v1/oura/callback" };
}

const call = (method: string, path: string, init: RequestInit = {}, d = deps()) =>
  handle(new Request(`https://x.supabase.co/oura/${path}`, { method, ...init }), d);

describe("Edge Function oura", () => {
  it("routes by the last path part", () => {
    expect(routeOf("https://x.supabase.co/functions/v1/oura/token")).toBe("token");
    expect(routeOf("http://localhost/oura/status/")).toBe("status");
  });

  it("asks for a signed-in user on Specimen's routes", async () => {
    for (const [method, path] of [["POST", "connect"], ["GET", "status"], ["POST", "disconnect"], ["POST", "token"], ["POST", "delete-account"], ["POST", "account-gone"]]) {
      const res = await call(method, path, { headers: { Authorization: "Bearer not-a-token" } });
      expect(res.status).toBe(401);
      expect(await res.json()).toEqual({ error: "Not signed in" });
    }
  });

  it("answers 404 for anything else: the server's sync and daily job are gone (local-first step 5)", async () => {
    expect((await call("POST", "sync")).status).toBe(404);
    expect((await call("POST", "cron")).status).toBe(404);
    expect((await call("GET", "token")).status).toBe(404);
    expect((await call("POST", "nope")).status).toBe(404);
  });

  it("sends Specimen back with the reason when Oura refuses, never a page", async () => {
    const res = await call("GET", "callback?state=app.abc&error=access_denied");
    expect(res.status).toBe(302);
    const to = new URL(res.headers.get("location")!);
    expect(`${to.protocol}//${to.host}`).toBe("specimen://oura");
    expect(to.searchParams.get("status")).toBe("error");
    expect(to.searchParams.get("message")).toContain("https://x.supabase.co/functions/v1/oura/callback");
  });

  it("answers a browser flow in plain text (Supabase serves no HTML)", async () => {
    const res = await call("GET", "callback?state=web");
    expect(res.status).toBe(400);
    expect(res.headers.get("content-type")).toContain("text/plain");
  });

  it("reads the bearer", () => {
    expect(bearer(new Request("https://x", { headers: { Authorization: "Bearer abc" } }))).toBe("abc");
    expect(bearer(new Request("https://x"))).toBeNull();
  });
});

const A = "00000000-0000-4000-8000-00000000000a";
const minutesAgo = (m: number) => new Date(Date.now() - m * 60_000).toISOString();

afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
});

describe("disconnect", () => {
  const connected = (): Record<string, Row[]> => ({ oura_tokens: [{ user_id: A, access_token: "x", refresh_token: "y" }], oura_connection: [{ user_id: A }] });

  it("answers ok only when both rows are deleted", async () => {
    const tables = connected();
    const res = await call("POST", "disconnect", { headers: { Authorization: "Bearer jwt-a" } }, { admin: fakeAdmin(tables, { "jwt-a": A }), callbackUrl: "" });
    expect([res.status, await res.json()]).toEqual([200, { ok: true }]);
    expect([tables.oura_tokens, tables.oura_connection]).toEqual([[], []]);
  });

  it("a failed delete answers 500 with the plain sentence and keeps the connection row", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    for (const failing of ["delete oura_tokens", "delete oura_connection"]) {
      const tables = connected();
      const admin = fakeAdmin(tables, { "jwt-a": A }, new Set([failing]));
      const res = await call("POST", "disconnect", { headers: { Authorization: "Bearer jwt-a" } }, { admin, callbackUrl: "" });
      expect([res.status, await res.json()], failing).toEqual([500, { error: SERVER_ERROR }]);
      expect(tables.oura_connection, failing).toEqual([{ user_id: A }]);
    }
    // The detail went to the log, not to the caller.
    expect(String(vi.mocked(console.error).mock.calls[0])).toContain("is down");
  });
});

describe("the callback's state check", () => {
  const STATE = "app.state-1";
  const pending = (createdAt: string): Record<string, Row[]> => ({
    oura_oauth_states: [{ state: STATE, user_id: A, code_verifier: "verifier-1", redirect_uri: "https://x/functions/v1/oura/callback", created_at: createdAt }],
  });
  /** Oura's token endpoint: records each form it gets. */
  const oura = () => {
    const forms: URLSearchParams[] = [];
    vi.stubEnv("OURA_TOKEN_KEY", Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64"));
    vi.stubEnv("OURA_CLIENT_ID", "client");
    vi.stubEnv("OURA_CLIENT_SECRET", "secret");
    vi.stubGlobal("fetch", async (_url: string, init?: RequestInit) => {
      forms.push(new URLSearchParams(String(init?.body)));
      return Response.json({ access_token: "access-1", refresh_token: "refresh-1", expires_in: 86_400, scope: "daily" });
    });
    return forms;
  };
  const back = async (tables: Record<string, Row[]>) => {
    const res = await call("GET", `callback?state=${STATE}&code=code-1`, {}, { admin: fakeAdmin(tables), callbackUrl: "" });
    expect(res.status).toBe(302);
    return new URL(res.headers.get("location")!).searchParams;
  };

  it("a valid state saves the connection under the state's user and sends its PKCE verifier", async () => {
    const forms = oura();
    const tables = pending(minutesAgo(2));
    expect((await back(tables)).get("status")).toBe("connected");
    expect(forms).toHaveLength(1);
    expect([forms[0].get("code"), forms[0].get("code_verifier"), forms[0].get("redirect_uri")]).toEqual(["code-1", "verifier-1", "https://x/functions/v1/oura/callback"]);
    expect(tables.oura_tokens.map((r) => r.user_id)).toEqual([A]);
    expect(tables.oura_connection.map((r) => r.user_id)).toEqual([A]);
    expect(tables.oura_oauth_states).toEqual([]);

    // Used once: the same link again is refused and asks Oura nothing.
    const again = await back(tables);
    expect([again.get("status"), again.get("message")]).toEqual(["error", "This link expired or was already used. Try connecting again."]);
    expect(forms).toHaveLength(1);
  });

  it("an 11-minute-old state is refused and saves nothing", async () => {
    const forms = oura();
    const tables = pending(minutesAgo(11));
    expect((await back(tables)).get("status")).toBe("error");
    expect(forms).toEqual([]);
    expect(tables.oura_tokens ?? []).toEqual([]);
  });

  it("a failed exchange says the plain sentence, never Oura's or the database's detail", async () => {
    vi.spyOn(console, "error").mockImplementation(() => {});
    oura();
    vi.stubGlobal("fetch", async () => Response.json({ error: "server_error" }, { status: 503 }));
    const q = await back(pending(minutesAgo(1)));
    expect([q.get("status"), q.get("message")]).toEqual(["error", SERVER_ERROR]);
  });
});
