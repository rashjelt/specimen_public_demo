/**
 * Oura tokens encrypted before they're stored (plan "Everything on the
 * phone", follow-up 7a): AES-256-GCM with the function secret
 * `OURA_TOKEN_KEY` (32 random bytes, base64), a fresh 12-byte IV each time,
 * and the user id and column as associated data, so a value copied to
 * another row or column doesn't open. Stored as `enc:v1:` + base64(IV +
 * ciphertext); anything without the prefix is a token saved before this
 * (read as plain, then encrypted by `dbTokenStore`). Web Crypto: the same
 * code in Deno and Node.
 */
import { env } from "./env.ts";

export const ENCRYPTED_PREFIX = "enc:v1:";

export type TokenColumn = "access_token" | "refresh_token";

export const isEncrypted = (stored: string) => stored.startsWith(ENCRYPTED_PREFIX);

let cached: { secret: string; key: Promise<CryptoKey> } | null = null;

/** The key from `OURA_TOKEN_KEY`; throws when it's unset or not 32 bytes. */
export function tokenKey(): Promise<CryptoKey> {
  const secret = env("OURA_TOKEN_KEY");
  if (!secret) throw new Error("OURA_TOKEN_KEY is not set");
  if (cached?.secret !== secret) {
    const raw = fromBase64(secret);
    if (raw.length !== 32) throw new Error("OURA_TOKEN_KEY must be 32 bytes in base64");
    cached = { secret, key: crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt", "decrypt"]) };
  }
  return cached.key;
}

const aad = (userId: string, column: TokenColumn) => new TextEncoder().encode(`oura_tokens:${userId}:${column}`);

export async function encryptToken(key: CryptoKey, plain: string, userId: string, column: TokenColumn): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const sealed = new Uint8Array(
    await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: aad(userId, column) }, key, new TextEncoder().encode(plain)),
  );
  const out = new Uint8Array(iv.length + sealed.length);
  out.set(iv);
  out.set(sealed, iv.length);
  return ENCRYPTED_PREFIX + toBase64(out);
}

/** The token as Oura sent it; a value saved before encryption is returned as it is. */
export async function decryptToken(key: CryptoKey, stored: string, userId: string, column: TokenColumn): Promise<string> {
  if (!isEncrypted(stored)) return stored;
  const bytes = fromBase64(stored.slice(ENCRYPTED_PREFIX.length));
  const plain = await crypto.subtle
    .decrypt({ name: "AES-GCM", iv: bytes.slice(0, 12), additionalData: aad(userId, column) }, key, bytes.slice(12))
    .catch(() => {
      throw new Error(`Oura ${column} doesn't decrypt (wrong OURA_TOKEN_KEY or a changed row)`);
    });
  return new TextDecoder().decode(plain);
}

function toBase64(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s);
}

function fromBase64(s: string): Uint8Array<ArrayBuffer> {
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}
