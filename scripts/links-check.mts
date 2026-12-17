// npm run links:check — opens every link on Insights → How the app works →
// Sources (HealthCore/ScienceSources.swift) and reports the ones that don't
// open. Not part of npm test: it needs the network, and publishers change.
// Many publishers refuse scripts (401, 403, 429); those are listed as
// blocked, to open by hand, not as broken. Exit code 1 when any is broken.
import { readFileSync } from "node:fs";

const SOURCES = "ios/Packages/HealthModules/Sources/HealthCore/ScienceSources.swift";
const BLOCKED = new Set([401, 403, 405, 429, 503]);

const links = [...readFileSync(SOURCES, "utf8").matchAll(/\bS\("([^"]+)", "([^"]+)"/g)].map((m) => ({ name: m[1], url: m[2] }));
const unique = [...new Map(links.map((l) => [l.url, l])).values()];

type Result = { name: string; url: string; status: number | string };

async function open(l: { name: string; url: string }): Promise<Result> {
  try {
    const res = await fetch(l.url, {
      redirect: "follow",
      headers: { "User-Agent": "Mozilla/5.0 (link check)", Accept: "text/html,application/pdf;q=0.9,*/*;q=0.8" },
      signal: AbortSignal.timeout(20_000),
    });
    await res.body?.cancel();
    return { ...l, status: res.status };
  } catch (e) {
    return { ...l, status: e instanceof Error ? e.message : String(e) };
  }
}

const results = await Promise.all(unique.map(open));
const ok = results.filter((r) => typeof r.status === "number" && r.status < 400);
const blocked = results.filter((r) => typeof r.status === "number" && BLOCKED.has(r.status));
const broken = results.filter((r) => !ok.includes(r) && !blocked.includes(r));

console.log(`${unique.length} links: ${ok.length} open, ${blocked.length} blocked by the site, ${broken.length} broken.`);
for (const r of blocked) console.log(`blocked ${r.status}: ${r.name} ${r.url}`);
for (const r of broken) console.log(`BROKEN ${r.status}: ${r.name} ${r.url}`);
process.exitCode = broken.length ? 1 : 0;
