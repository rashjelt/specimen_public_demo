import { defineConfig } from "vitest/config";

// The two-user RLS test on local Supabase (`npm run test:rls`): one file,
// its steps in order, with time for real HTTP calls.
export default defineConfig({
  test: {
    include: ["supabase/tests/rls/**/*.test.ts"],
    fileParallelism: false,
    testTimeout: 30_000,
    hookTimeout: 60_000,
  },
});
