/**
 * Oura access tokens with single-use refresh tokens ("invalidated after
 * being used"). Rules:
 *   1. Never refresh concurrently: claim a short lease atomically first.
 *   2. Save the new pair atomically, conditioned on the old refresh token
 *      (compare-and-swap), and release the lease in the same write.
 * The store is injected so this logic is unit-tested without a database.
 */

export interface TokenSet {
  accessToken: string;
  refreshToken: string;
  expiresAt: number; // epoch ms
}

export interface TokenStore {
  read(): Promise<TokenSet | null>;
  /** Atomically take the refresh lease if free/expired; returns the current tokens, or null if someone else holds it. */
  claim(now: number, leaseMs: number): Promise<TokenSet | null>;
  /** Save new tokens only if the stored refresh token is still `oldRefresh`; clears the lease. Returns false if the CAS failed. */
  save(next: TokenSet, oldRefresh: string): Promise<boolean>;
  release(): Promise<void>;
}

export class OuraNotConnected extends Error {
  constructor() {
    super("Oura is not connected");
  }
}

export class OuraReconnectNeeded extends Error {
  constructor(detail: string) {
    super(`Oura needs to be reconnected (${detail})`);
  }
}

/** Refresh this long before expiry. */
export const REFRESH_MARGIN_MS = 5 * 60_000;
const LEASE_MS = 30_000;

const fresh = (t: TokenSet, now: number) => t.expiresAt - now > REFRESH_MARGIN_MS;

export async function getAccessToken(
  store: TokenStore,
  refresh: (refreshToken: string) => Promise<TokenSet>,
  opts: { now?: () => number; sleep?: (ms: number) => Promise<void>; attempts?: number } = {},
): Promise<string> {
  const now = opts.now ?? Date.now;
  const sleep = opts.sleep ?? ((ms: number) => new Promise((r) => setTimeout(r, ms)));
  const attempts = opts.attempts ?? 8;

  const current = await store.read();
  if (!current) throw new OuraNotConnected();
  if (fresh(current, now())) return current.accessToken;

  for (let i = 0; i < attempts; i++) {
    const claimed = await store.claim(now(), LEASE_MS);
    if (claimed) {
      // Someone may have refreshed between our read and the claim.
      if (fresh(claimed, now())) {
        await store.release();
        return claimed.accessToken;
      }
      let next: TokenSet;
      try {
        next = await refresh(claimed.refreshToken);
      } catch (e) {
        await store.release();
        throw e;
      }
      // The old refresh token is now spent: saving the new one must not be lost.
      for (let k = 0; k < 3; k++) {
        try {
          if (await store.save(next, claimed.refreshToken)) return next.accessToken;
          throw new OuraReconnectNeeded("token changed during refresh");
        } catch (e) {
          if (e instanceof OuraReconnectNeeded || k === 2) throw e;
          await sleep(300);
        }
      }
    }
    // Another request is refreshing: wait for it and use its result.
    await sleep(1000);
    const t = await store.read();
    if (!t) throw new OuraNotConnected();
    if (fresh(t, now())) return t.accessToken;
  }
  throw new Error("Oura token refresh is busy — try again");
}
