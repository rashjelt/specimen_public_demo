/**
 * A server setting by name, in the Supabase Edge Function (Deno's
 * `Deno.env`) and under Vitest (Node's `process.env`). Unset or empty is undefined.
 */
type DenoEnv = { Deno?: { env: { get(name: string): string | undefined } } };

export function env(name: string): string | undefined {
  const deno = (globalThis as DenoEnv).Deno;
  const value = deno ? deno.env.get(name) : typeof process !== "undefined" ? process.env[name] : undefined;
  return value || undefined;
}
