import { configDefaults, defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    // Claude Code's own files: other git worktrees test their own code, and
    // the main folder's untracked hook script guard.test.mjs runs with node.
    // The two-user RLS test needs local Supabase: `npm run test:rls`.
    exclude: [...configDefaults.exclude, ".claude/**", "supabase/tests/rls/**"],
  },
});
