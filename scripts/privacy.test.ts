import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

// Going public step 1 (docs/going-public-plan.md, answer 9a): the repo will
// be shown, so no Supabase project address, JWT or real email may be tracked;
// nor a home folder path, Supabase's newer keys, an Apple team id or a
// dashboard address (added 2026-12-17).
// scripts/publish.sh runs this before every snapshot. A planted value in the
// cases below proves each pattern still catches what it is for.

/** A hosted project's address: a 20-letter ref; `x`, `<project>` and `your-project-ref` don't match. */
const PROJECT = /\b[a-z0-9]{20}\.supabase\.(?:co|in)\b/;
/** Three base64url parts, the first two JSON objects (`eyJ` is `{"`). */
const JWT = /\beyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}/;
/**
 * A Mac home folder, `/Users/<name>/`. The leading slash keeps the app's own
 * `Users/<id>/` data folder (docs/architecture.md, LocalDatabase.swift) out.
 */
const HOME = /(?:^|[^A-Za-z0-9_.~-])\/Users\/[A-Za-z0-9._-]+/;
/** Supabase's newer keys; a placeholder such as `sb_publishable_...` is too short. */
const NEW_KEY = /\bsb_(?:publishable|secret)_[A-Za-z0-9_-]{16,}/;
/** An Apple team id set in an xcconfig, project.pbxproj or project.yml; the example's `YOURTEAMID` passes. */
const TEAM = /\b(?:DEVELOPMENT_TEAM(?:\[[^\]]*\])?|DevelopmentTeam)["']?\s*[=:]\s*["']?(?!YOURTEAMID\b)[A-Z0-9]{10}\b/;
/** The Supabase dashboard of one project, new or old address; `<ref>` or `your-project-ref` don't match. */
const DASHBOARD = /(?:supabase\.com\/dashboard|app\.supabase\.(?:com|io))\/project\/[a-z0-9]{20}\b/;
const EMAIL = /[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}/g;
const PLACEHOLDER = /@example\.(?:org|com)$/i;

/**
 * Emails allowed outside the placeholders, each in one file only: Supabase's
 * commented sample in config.toml, and the AI trailer the guard's test feeds
 * the hook (it must stay in a commit message the hook allows).
 */
// Written in two parts, so this file itself holds no whole address.
const SAMPLE = ["admin", "email.com"].join("@");
const TRAILER = ["noreply", "anthropic.com"].join("@");
const ALLOWED: Record<string, { email: string; commentedOnly: boolean }[]> = {
  "supabase/config.toml": [{ email: SAMPLE, commentedOnly: true }],
  ".claude/hooks/guard.test.mjs": [{ email: TRAILER, commentedOnly: false }],
};

/** What in one file's text would leak, as "line N: why". Pure. */
export function leaks(path: string, text: string): string[] {
  const found: string[] = [];
  text.split("\n").forEach((line, i) => {
    const at = `${path}:${i + 1}`;
    if (PROJECT.test(line)) found.push(`${at}: a Supabase project address`);
    if (JWT.test(line)) found.push(`${at}: a JWT`);
    if (HOME.test(line)) found.push(`${at}: a home folder path`);
    if (NEW_KEY.test(line)) found.push(`${at}: a Supabase key`);
    if (TEAM.test(line)) found.push(`${at}: an Apple team id`);
    if (DASHBOARD.test(line)) found.push(`${at}: a Supabase dashboard address`);
    for (const [email] of line.matchAll(EMAIL)) {
      if (PLACEHOLDER.test(email)) continue;
      const ok = (ALLOWED[path] ?? []).some(
        (a) => a.email === email && (!a.commentedOnly || /^\s*#/.test(line)),
      );
      if (!ok) found.push(`${at}: an email address (${email})`);
    }
  });
  return found;
}

/** Binary files hold a NUL in their first 8 KB, as git decides. */
const isText = (bytes: Buffer) => !bytes.subarray(0, 8000).includes(0);

describe("no address, key or email in the tree", () => {
  it("every tracked text file is clean", () => {
    const files = execFileSync("git", ["ls-files", "-z"], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 })
      .split("\0")
      .filter(Boolean);
    expect(files.length).toBeGreaterThan(100);
    const found = files.flatMap((f) => {
      const bytes = readFileSync(f);
      return isText(bytes) ? leaks(f, bytes.toString("utf8")) : [];
    });
    expect(found).toEqual([]);
  });
});

describe("the patterns catch planted values", () => {
  // Made up here: a 20-letter ref and a JWT assembled from parts, so this
  // file itself never holds one whole.
  const ref = "abcdefghij" + "klmnopqrst";
  const jwt = ["eyJhbGciOiJIUzI1NiJ9", "eyJyb2xlIjoiYW5vbiJ9", "c2lnbmF0dXJlLXZhbHVl"].join(".");
  const person = ["jane.doe", "gmail.com"].join("@");
  const home = ["", "Users", "janedoe"].join("/");
  const key = "AbCdEfGh" + "1234_5678-ijkl";
  const team = "AB12CD" + "34EF";

  it.each([
    ["a project address", "ios/Config/x.xcconfig", `SUPABASE_HOST = ${ref}.supabase.co`, "a Supabase project address"],
    ["a project URL", "lib/x.ts", `fetch("https://${ref}.supabase.co/rest/v1/")`, "a Supabase project address"],
    ["a JWT", "lib/x.ts", `anonKey: "${jwt}"`, "a JWT"],
    ["a real-looking email", "lib/x.ts", `contact: "${person}"`, "an email address"],
    ["the config sample outside a comment", "supabase/config.toml", `admin_email = "${SAMPLE}"`, "an email address"],
    ["a home path", "lib/x.ts", `// see ${home}/Desktop/notes.md`, "a home folder path"],
    ["a quoted home path", "scripts/x.sh", `cd "${home}/Code"`, "a home folder path"],
    ["a home path ending a sentence", "lib/x.ts", `// the clone is in ${home}.`, "a home folder path"],
    ["a home path in a variable", "scripts/x.sh", `HOME=${home}`, "a home folder path"],
    ["a per-SDK team id", "ios/x.pbxproj", `\t\t\t\t"DEVELOPMENT_TEAM[sdk=iphoneos*]" = ${team};`, "an Apple team id"],
    ["a single-quoted team id", "ios/project.yml", `    DEVELOPMENT_TEAM: '${team}'`, "an Apple team id"],
    ["an old dashboard address", "docs/x.md", `https://app.supabase.com/project/${ref}/api`, "a Supabase dashboard address"],
    ["a publishable key", "ios/Config/x.xcconfig", `SUPABASE_ANON_KEY = sb_publishable_${key}`, "a Supabase key"],
    ["a secret key", "lib/x.ts", `const k = "sb_secret_${key}"`, "a Supabase key"],
    ["a team id in an xcconfig", "ios/Config/x.xcconfig", `DEVELOPMENT_TEAM = ${team}`, "an Apple team id"],
    ["a team id in a project file", "ios/x.pbxproj", `\t\t\t\tDEVELOPMENT_TEAM = ${team};`, "an Apple team id"],
    ["a team id in project.yml", "ios/project.yml", `    DEVELOPMENT_TEAM: "${team}"`, "an Apple team id"],
    ["a dashboard address", "docs/x.md", `https://supabase.com/dashboard/project/${ref}/settings/api`, "a Supabase dashboard address"],
  ])("fails on %s", (_, path, line, why) => {
    expect(leaks(path, line).join()).toContain(why);
  });

  it.each([
    ["the tests' stand-in host", 'URL(string: "https://x.supabase.co")'],
    ["the docs' placeholder", "https://<project>.supabase.co/functions/v1/oura/callback"],
    ["the example config", "SUPABASE_HOST = your-project-ref.supabase.co"],
    ["an example.org email", "Specimen/0.1 (alias@example.org)"],
    ["an example.com email", "someone@example.com"],
    ["a package scope", '"@types/node": "^22.0.0"'],
    ["a Swift attribute", "@MainActor final class AppModel"],
    ["the app's own Users folder", "the demo's in `Users/<demo id>/`. Columns kept"],
    ["a restore test's Users path", '"Users/de300000-0000-4000-8000-000000000000/health.sqlite"'],
    ["a home path written as ~", "~/project/folder"],
    ["a key placeholder", "SUPABASE_ANON_KEY = sb_publishable_..."],
    ["the example team id", "DEVELOPMENT_TEAM = YOURTEAMID"],
    ["a team id taken from a setting", 'DEVELOPMENT_TEAM = "$(DEVELOPMENT_TEAM)";'],
    ["a dashboard placeholder", "https://supabase.com/dashboard/project/<ref>/settings/api"],
  ])("passes %s", (_, line) => {
    expect(leaks("lib/x.ts", line)).toEqual([]);
  });

  it("passes the config sample only in its comment", () => {
    expect(leaks("supabase/config.toml", `# admin_email = "${SAMPLE}"`)).toEqual([]);
    expect(leaks("lib/x.ts", `# admin_email = "${SAMPLE}"`)).not.toEqual([]);
  });
});
