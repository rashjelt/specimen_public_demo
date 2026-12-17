import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

// Insights → How the app works → Sources lists what each science number in
// the app's text rests on (HealthCore/ScienceSources.swift, its values read
// from the constants themselves). This keeps the list complete as the app
// changes: a study the app's text names, a sentence leaning on "studies",
// and a science-marked constant that How states each need an entry.
// Failing: add the entry to ScienceSources (its docs copy is held equal by
// ScienceSourcesTests), or put the case on a list below with its reason.

const CORE = "ios/Packages/HealthModules/Sources/HealthCore/";
const SOURCES = CORE + "ScienceSources.swift";
const APP_TEXT = ["ios/HealthApp", "ios/Packages/HealthModules/Sources"];

const sources = readFileSync(SOURCES, "utf8");
const studyNames = new Set([...sources.matchAll(/\bS\("([^"]+)", "/g)].map((m) => m[1]));
const entryIds = new Set([...sources.matchAll(/\bid: "([^"]+)", title:/g)].map((m) => m[1]));

/** App text that says "study" or "studies" without naming one, and the entry it leans on. */
const STUDY_WORDS: Record<string, string> = {
  "unless studies point elsewhere": "indirect",
  "where studies point that way": "pull-biceps",
  "Estimates from studies": "biotin",
};

/** Science-marked constants How states that aren't claims about the body. */
const NOT_SCIENCE: Record<string, string> = {
  "Today.swift#gymGoal": "own setting (Settings → Gym)",
  "Today.swift#gymStreakMin": "own setting's streak rule",
  "ActivityMinutes.swift#gymMinInside": "method: when a Watch workout counts as the Gym session",
  "EveningActivity.swift#windowDays": "method: how many evenings make your usual",
  "DoseResponse.swift#fitNights": "method: nights before the fit",
  "DoseResponse.swift#phoneMatchBedtimeMin": "method: matching nights by bedtime",
  "EnergyLearning.swift#windowDays": "method: weeks of food log",
  "FoodTables.swift#labelDiffers": "own rule: when a value differs from the label (EU law sets no energy tolerance)",
  "NutrientGaps.swift#clearGapBelow": "method: when Insights names a gap",
  "NutrientGaps.swift#minCoverage": "method: label coverage before a gap is named",
  "SleepRegularity.swift#windowDays": "method: nights in the regularity window",
  "NightsOut.swift#autoEndHours": "method: a night out ends this long after its last log",
  "NightSummary.swift#wakingHours": "method: how far back before a sleep its logs reach",
  "SleepRegularity.swift#offMin":"method: a cut-off for a late night the user chose (no study, decisions.md 2026-12-06)",
  "MicroSums.swift#coveredMin": "method: label coverage",
  "NightOutcomes.swift#baselineNights": "method: nights in your normal",
  "Nutrition.swift#fastingMaxKcal": "method: what counts as a fasting day",
  "Substances.swift#caffeineDelayMin": "method: drinking takes a while after the tap",
  "WearFill.swift#minWorn": "method: a day worn enough",
  "WearFill.swift#usualDays": "method: days in your usual",
  "WeightTrend.swift#alpha": "method: trend smoothing",
  "WeightTrend.swift#changeDays": "method: the change's length",
  // Tied in docs/audit-one-constant-plan.md step 4.
  "FoodDay.swift#rolloverHours": "method: when the food day turns (Oura's activity day)",
  "SleepRegularity.swift#occasionalShare": "method: when late nights are few enough to set aside",
  "Readiness.swift#frequentShare": "method: when a late substance is your normal",
  "LateDoses.swift#patternNights": "method: nights looked back for that pattern",
  "NightReasons.swift#aidShare": "method: when a sleep aid is named",
  "Muscles.swift#shareSteps": "method: the ¼-step grid of shares",
  "AffectsSleep.swift#defaultLateHours": "own setting's starting value (Late within)",
  "ActivityMinutes.swift#gymMinMinutes": "method: a session too short to count",
  "Energy.swift#minCoverage": "method: food logged enough for a check",
  "Energy.swift#minSpanDays": "method: weigh-ins far enough apart for a check",
  "EnergyLearning.swift#learnDays": "method: how far back checks are used",
  "EnergyLearning.swift#maxStep": "method: the most one week moves the estimate",
  "FoodMix.swift#share": "method: weight covered before a mix's nutrient is filled",
  "Nutrition.swift#alcoholKcalPerG": "EU labelling convention",
};

/** Every .swift file under `dir`. */
function swiftFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const path = join(dir, e.name);
    if (e.isDirectory()) return swiftFiles(path);
    return e.name.endsWith(".swift") ? [path] : [];
  });
}

/** Text shown in the app: string literals outside comments ("""…""" blocks included). */
function appStrings(source: string): string[] {
  const out: string[] = [];
  let block: string[] | null = null;
  for (const raw of source.split("\n")) {
    const line = raw.trim();
    if (block) {
      if (line.startsWith('"""')) {
        out.push(block.join(" "));
        block = null;
      } else block.push(line);
      continue;
    }
    if (line.startsWith("//")) continue;
    if (line.endsWith('"""')) {
      block = [];
      continue;
    }
    for (const m of line.matchAll(/"((?:[^"\\]|\\.)*)"/g)) out.push(m[1]);
  }
  return out;
}

const NAME = String.raw`(?:de )?\p{Lu}[\p{L}'’-]*`;
/** "Pelland 2026", "de Zambotti 2021", "NNR (2023)": a name and a year. */
const CITATION = new RegExp(String.raw`\b(${NAME}) \(?((?:19|20)\d{2})\)?`, "gu");
/** "Lee et al.": the name must start an entry's study name. */
const ET_AL = new RegExp(String.raw`\b(${NAME}) et al\.`, "gu");
const STUDY_WORD = /\bstud(?:y|ies)\b/i;

type Found = { what: string; file: string };

function sweep(): { unlisted: Found[]; unnamed: Found[] } {
  const unlisted: Found[] = [];
  const unnamed: Found[] = [];
  for (const dir of APP_TEXT) {
    for (const file of swiftFiles(dir)) {
      if (file === SOURCES) continue;
      for (const s of appStrings(readFileSync(file, "utf8"))) {
        let named = false;
        for (const m of s.matchAll(CITATION)) {
          const name = `${m[1]} ${m[2]}`;
          if (studyNames.has(name)) named = true;
          else if (!/^(?:In|Since|From|Until|By|Of|On|At|To)$/.test(m[1])) unlisted.push({ what: name, file });
        }
        for (const m of s.matchAll(ET_AL)) {
          if ([...studyNames].some((n) => n.startsWith(`${m[1]} `))) named = true;
          else unlisted.push({ what: `${m[1]} et al.`, file });
        }
        if (STUDY_WORD.test(s) && !named && !Object.keys(STUDY_WORDS).some((k) => s.includes(k))) {
          unnamed.push({ what: s.slice(0, 80), file });
        }
      }
    }
  }
  return { unlisted, unnamed };
}

/** The HealthCore constants how-numbers.test.ts ties to How text, as "File.swift#name". */
function howConstants(): string[] {
  const text = readFileSync("scripts/how-numbers.test.ts", "utf8");
  return [...new Set([...text.matchAll(/\b(?:c|list)\("([A-Za-z]+\.swift)", "([A-Za-z]+)"/g)].map((m) => `${m[1]}#${m[2]}`))];
}

function scienceMarked(key: string): boolean {
  const [file, name] = key.split("#");
  const line = readFileSync(CORE + file, "utf8").split("\n").find((l) => new RegExp(`static let ${name}\\b`).test(l));
  if (!line) throw new Error(`${file}: no constant ${name}`);
  return line.includes("science: decisions.md");
}

describe("Sources", () => {
  const { unlisted, unnamed } = sweep();

  it("lists every study the app's text names", () => {
    expect(unlisted.map((f) => `${f.what} (${f.file})`)).toEqual([]);
  });

  it("ties every unnamed 'study' or 'studies' in the app's text to an entry", () => {
    expect(unnamed.map((f) => `${f.what}… (${f.file})`)).toEqual([]);
    for (const id of Object.values(STUDY_WORDS)) expect(entryIds.has(id), id).toBe(true);
  });

  it("has an entry for every science-marked constant How states, unless it's a method or own setting", () => {
    const missing = howConstants()
      .filter((key) => scienceMarked(key) && !(key in NOT_SCIENCE))
      .filter((key) => !new RegExp(`\\.${key.split("#")[1]}\\b`).test(sources));
    expect(missing).toEqual([]);
    // A constant that left How text or lost its mark leaves this list.
    const stale = Object.keys(NOT_SCIENCE).filter((key) => !howConstants().includes(key) || !scienceMarked(key));
    expect(stale).toEqual([]);
  });

  it("reads the list and finds citations", () => {
    expect(studyNames.size).toBeGreaterThan(30);
    expect(entryIds.has("alcohol-mark")).toBe(true);
    expect(howConstants().length).toBeGreaterThan(30);
  });
});
