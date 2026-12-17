// The Edge Function `oura`: Deno's side only. Every route and rule is in
// lib/oura/edge.ts (plain TypeScript, tested with Vitest); this file gives
// it the service-role client and its own callback address.
// Excluded from tsconfig.json (Deno globals).
import { createClient } from "@supabase/supabase-js";
import type { Database } from "../../database.types.ts";
import { handle } from "../../../lib/oura/edge.ts";

const url = Deno.env.get("SUPABASE_URL")!;
const admin = createClient<Database>(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false, autoRefreshToken: false },
});

Deno.serve((req) => handle(req, { admin, callbackUrl: `${url}/functions/v1/oura/callback` }));
