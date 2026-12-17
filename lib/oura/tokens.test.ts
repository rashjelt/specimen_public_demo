import { describe, it, expect } from "vitest";
import { missingScopes } from "./connection";
import { getAccessToken, OuraNotConnected, OuraReconnectNeeded, type TokenSet, type TokenStore } from "./tokens";

// The stored Oura sign-in: refreshed once, never with a spent refresh token
// (kept from oura.test.ts when the server's sync went, local-first step 5).

function memStore(initial: TokenSet | null) {
  let tokens = initial;
  let leaseUntil = 0;
  const calls = { saves: 0 };
  const store: TokenStore = {
    async read() {
      return tokens && { ...tokens };
    },
    async claim(now, leaseMs) {
      if (!tokens || leaseUntil > now) return null;
      leaseUntil = now + leaseMs;
      return { ...tokens };
    },
    async save(next, oldRefresh) {
      calls.saves++;
      if (!tokens || tokens.refreshToken !== oldRefresh) return false;
      tokens = { ...next };
      leaseUntil = 0;
      return true;
    },
    async release() {
      leaseUntil = 0;
    },
  };
  return { store, calls, get: () => tokens };
}

const NOW = 1_800_000_000_000;
const opts = { now: () => NOW, sleep: async () => {} };

describe("getAccessToken", () => {
  it("returns a fresh token without refreshing", async () => {
    const { store } = memStore({ accessToken: "a1", refreshToken: "r1", expiresAt: NOW + 3_600_000 });
    let refreshed = 0;
    const t = await getAccessToken(store, async () => (refreshed++, { accessToken: "x", refreshToken: "y", expiresAt: 0 }), opts);
    expect(t).toBe("a1");
    expect(refreshed).toBe(0);
  });

  it("refreshes an expiring token once and stores the rotated refresh token", async () => {
    const m = memStore({ accessToken: "a1", refreshToken: "r1", expiresAt: NOW + 60_000 });
    const used: string[] = [];
    const t = await getAccessToken(
      m.store,
      async (rt) => {
        used.push(rt);
        return { accessToken: "a2", refreshToken: "r2", expiresAt: NOW + 86_400_000 };
      },
      opts,
    );
    expect(t).toBe("a2");
    expect(used).toEqual(["r1"]);
    expect(m.get()?.refreshToken).toBe("r2");
  });

  it("never uses a refresh token twice under concurrency", async () => {
    const m = memStore({ accessToken: "a1", refreshToken: "r1", expiresAt: NOW + 60_000 });
    const used: string[] = [];
    const refresh = async (rt: string) => {
      used.push(rt);
      await new Promise((r) => setTimeout(r, 5));
      return { accessToken: `a-${rt}`, refreshToken: `${rt}+`, expiresAt: NOW + 86_400_000 };
    };
    const realSleep = { now: () => NOW, sleep: (ms: number) => new Promise<void>((r) => setTimeout(r, ms / 100)) };
    const results = await Promise.all([
      getAccessToken(m.store, refresh, realSleep),
      getAccessToken(m.store, refresh, realSleep),
      getAccessToken(m.store, refresh, realSleep),
    ]);
    expect(used).toEqual(["r1"]);
    expect(new Set(results)).toEqual(new Set(["a-r1"]));
    expect(m.get()?.refreshToken).toBe("r1+");
  });

  it("releases the lease when the refresh call fails", async () => {
    const m = memStore({ accessToken: "a1", refreshToken: "r1", expiresAt: NOW });
    await expect(
      getAccessToken(m.store, async () => {
        throw new OuraReconnectNeeded("invalid_grant");
      }, opts),
    ).rejects.toBeInstanceOf(OuraReconnectNeeded);
    expect(await m.store.claim(NOW, 1000)).not.toBeNull(); // lease was released
  });

  it("throws when not connected", async () => {
    await expect(getAccessToken(memStore(null).store, async () => ({ accessToken: "", refreshToken: "", expiresAt: 0 }), opts)).rejects.toBeInstanceOf(
      OuraNotConnected,
    );
  });
});

describe("missingScopes", () => {
  it("reads Oura's extapi: prefix", () => {
    expect(missingScopes("extapi:daily extapi:heartrate")).toEqual(["personal", "workout", "tag", "session", "spo2", "heart_health"]);
    expect(missingScopes("personal daily heartrate workout tag session spo2 heart_health")).toEqual([]);
    expect(missingScopes(null)).toHaveLength(8);
  });
});
