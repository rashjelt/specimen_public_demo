import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { HOW_TEXT } from "./how-text";

// How the app works states many of Specimen's numbers as plain text
// (HowText.swift, docs/how-the-app-works.md). Each phrase below is tied to
// the Swift constant it states: the test reads the constant from its source
// file, so a changed number fails here until every sentence stating it is
// updated (the user's request 2026-11-22). A new number in How text gets
// its line here.

const CORE = "ios/Packages/HealthModules/Sources/HealthCore/";
const FULL_DOC = "docs/how-the-app-works.md";

/** The value of `static let <name>` in a HealthCore file (one field of a tuple with `field`). */
function constant(file: string, name: string, field?: string): number {
  const src = readFileSync(CORE + file, "utf8");
  const found = [...src.matchAll(new RegExp(`static let ${name} = ([^\\n]+?)\\s*(?://.*)?\\n`, "g"))];
  if (found.length !== 1) throw new Error(`${file}: ${found.length} constants named ${name}`);
  let text = found[0][1];
  if (field) {
    const f = text.match(new RegExp(`\\b${field}: (-?[0-9.]+)`));
    if (!f) throw new Error(`${file}: ${name} has no field ${field}`);
    text = f[1];
  }
  const n = Number(text);
  if (!Number.isFinite(n)) throw new Error(`${file}: ${name} is not a plain number (${text})`);
  return n;
}

/** The numbers of `static let <name> = [a, b, …]` in a HealthCore file. */
function list(file: string, name: string): number[] {
  const src = readFileSync(CORE + file, "utf8");
  const found = [...src.matchAll(new RegExp(`static let ${name} = \\[([^\\]\\n]+)\\]`, "g"))];
  if (found.length !== 1) throw new Error(`${file}: ${found.length} lists named ${name}`);
  const ns = found[0][1].split(",").map((s) => Number(s.trim()));
  if (!ns.every(Number.isFinite)) throw new Error(`${file}: ${name} is not a list of plain numbers`);
  return ns;
}

const fmt = (n: number) => String(Number(n.toFixed(6)));
/** An hour on the 24-hour clock: 4 → "04". */
const pad2 = (n: number) => String(n).padStart(2, "0");
const half = (n: number) => ({ 0.25: "¼", 0.5: "½", 0.75: "¾" })[n] ?? fmt(n);
const word = (n: number) => (n === 0.5 ? "half" : fmt(n));

type Entry = {
  /** Text with `{}` where each number stands. */
  phrase: string;
  values: () => string[];
  /** Where the phrase must appear at least once; elsewhere every match must still be right. */
  mustIn?: "how" | "doc";
};

const c = constant;
/** CaffeineBigDose's two limits: large mg and hours, then medium mg and hours. */
const bigDose = () => [
  fmt(c("LateDoses.swift", "large", "mg")),
  fmt(c("LateDoses.swift", "large", "withinH")),
  fmt(c("LateDoses.swift", "medium", "mg")),
  fmt(c("LateDoses.swift", "medium", "withinH")),
];
const E: Entry[] = [
  { phrase: "your last {} nights not left out as marked", values: () => [fmt(c("NightOutcomes.swift", "baselineNights"))] },
  { phrase: "Under {} nights with it or {} clean nights", values: () => [fmt(c("DoseResponse.swift", "fitNights")), fmt(c("DoseResponse.swift", "fitNights"))] },
  { phrase: "From {} late and {} early nights", values: () => [fmt(c("DoseResponse.swift", "fitNights")), fmt(c("DoseResponse.swift", "fitNights"))] },
  { phrase: "with a bedtime within {} hours", values: () => [fmt(c("DoseResponse.swift", "phoneMatchBedtimeMin") / 60)] },
  { phrase: "at least {} sessions logged in Gym (1 at a gym frequency of 1). The goal is the gym frequency in Settings → Gym, {} a week at first", values: () => [fmt(c("Today.swift", "gymStreakMin")), fmt(c("Today.swift", "gymGoal"))] },
  { phrase: "the gym frequency in Settings → Gym, {} sessions a week at first", values: () => [fmt(c("Today.swift", "gymGoal"))], mustIn: "doc" },
  { phrase: "(about {} % of food)", values: () => [fmt(c("EnergyLearning.swift", "tefShare") * 100)] },
  { phrase: "each Sunday, {} weeks of food log", values: () => [fmt(c("EnergyLearning.swift", "windowDays") / 7)] },
  { phrase: "for that time of day, from the last {} days", values: () => [fmt(c("WearFill.swift", "usualDays"))] },
  { phrase: "A past day worn under {} %", values: () => [fmt(c("WearFill.swift", "minWorn") * 100)] },
  { phrase: "at least {} its minutes inside a Gym session", values: () => [word(c("ActivityMinutes.swift", "gymMinInside"))] },
  { phrase: "a leg set (quads, hamstrings or glutes first) {} kcal per kg of your weight, any other set {}, a warm-up {} of a set; at most {} MET for the session's length. With no sets logged, {} MET", values: () => [fmt(c("ActivityMinutes.swift", "gymKcalPerKgSet", "leg")), fmt(c("ActivityMinutes.swift", "gymKcalPerKgSet", "upper")), fmt(c("ActivityMinutes.swift", "gymWarmupShare")), fmt(c("ActivityMinutes.swift", "gymMaxMet")), fmt(c("ActivityMinutes.swift", "gymMinMet"))] },
  { phrase: "With no sets logged, {} MET. A set's muscle", values: () => [fmt(c("ActivityMinutes.swift", "gymMinMet"))], mustIn: "doc" },
  { phrase: "your usual evenings of the last {} days", values: () => [fmt(c("EveningActivity.swift", "windowDays"))] },
  { phrase: "Insights calls a gap only under {} % of the target, when foods covering {} % of your calories", values: () => [fmt(c("NutrientGaps.swift", "clearGapBelow") * 100), fmt(c("NutrientGaps.swift", "minCoverage") * 100)] },
  { phrase: "within {} % or {} g, {} kcal, as the label warning", values: () => [fmt(c("FoodTables.swift", "labelDiffers", "share") * 100), fmt(c("FoodTables.swift", "labelDiffers", "grams")), fmt(c("FoodTables.swift", "labelDiffers", "kcal"))], mustIn: "doc" },
  { phrase: "within {} % or {} g ({} kcal) of Fineli's", values: () => [fmt(c("FoodTables.swift", "labelDiffers", "share") * 100), fmt(c("FoodTables.swift", "labelDiffers", "grams")), fmt(c("FoodTables.swift", "labelDiffers", "kcal"))], mustIn: "doc" },
  { phrase: "differs from the form's by more than {} % and by more than {} g ({} kcal)", values: () => [fmt(c("FoodTables.swift", "labelDiffers", "share") * 100), fmt(c("FoodTables.swift", "labelDiffers", "grams")), fmt(c("FoodTables.swift", "labelDiffers", "kcal"))], mustIn: "doc" },
  { phrase: "by more than {} % and more than {} kcal. Not for a product with alcohol", values: () => [fmt(c("FoodTables.swift", "labelDiffers", "share") * 100), fmt(c("FoodTables.swift", "labelDiffers", "kcal"))], mustIn: "doc" },
  { phrase: "a day with {} kcal or less and no meal", values: () => [fmt(c("Nutrition.swift", "fastingMaxKcal"))] },
  { phrase: "working set counts {} for each muscle it trains fully", values: () => [fmt(c("Muscles.swift", "fullShare"))] },
  { phrase: "for each it works indirectly: {} unless studies point elsewhere", values: () => [half(c("Muscles.swift", "indirectShare"))] },
  { phrase: "A lat pulldown is {} for biceps (studies) and {} for forearms", values: () => [half(c("ExerciseCatalog.swift", "pullBiceps")), half(c("ExerciseCatalog.swift", "gripForearms"))] },
  { phrase: "at least {} sets per muscle a week; over {} still helps", values: () => [fmt(c("Muscles.swift", "hardSetBand", "low")), fmt(c("Muscles.swift", "hardSetBand", "high"))] },
  { phrase: "a working set without RIR counts as {}", values: () => [fmt(c("Strength.swift", "assumedRir"))] },
  { phrase: "daily weigh-ins ({} % smoothing)", values: () => [fmt(c("WeightTrend.swift", "alpha") * 100)] },
  { phrase: "The {}-day change", values: () => [fmt(c("WeightTrend.swift", "changeDays"))] },
  { phrase: "your own {}-day average from the same device", values: () => [fmt(c("Today.swift", "hrvAverageDays"))] },
  { phrase: "vary over the last {} nights", values: () => [fmt(c("SleepRegularity.swift", "windowDays"))] },
  { phrase: "nights more than {} h off are left out", values: () => [fmt(c("SleepRegularity.swift", "offMin") / 60)] },
  { phrase: "Nights falling asleep or waking more than {} h off your usual time", values: () => [fmt(c("SleepRegularity.swift", "offMin") / 60)], mustIn: "doc" },
  { phrase: "Under {} hours is a late last meal", values: () => [fmt(c("MealTiming.swift", "splitMin") / 60)] },
  { phrase: "Why {} hours: eating within {} hours of bed", values: () => [fmt(c("MealTiming.swift", "splitMin") / 60), fmt(c("MealTiming.swift", "splitMin") / 60)] },
  { phrase: "It counts {} minutes later", values: () => [fmt(c("Substances.swift", "caffeineDelayMin"))] },
  { phrase: "halves every {} hours", values: () => [fmt(c("CaffeineClearance.swift", "halfLifeHours"))] },
  { phrase: "halved every {} h", values: () => [fmt(c("CaffeineClearance.swift", "halfLifeHours"))], mustIn: "doc" },
  { phrase: "caffeine-free level, Normal: {} mg", values: () => [fmt(c("DoseResponse.swift", "normalMg", "free"))] },
  { phrase: "A big dose: at least {} mg within {} h of sleep or {} mg within {} h", values: () => bigDose() },
  { phrase: "at least {} mg within {} hours of falling asleep or {} mg within {} hours", values: () => bigDose(), mustIn: "doc" },
  // What the medium dose leaves at sleep onset at the 4 h half-life (107 × 0.5^2.2 = 23.3).
  {
    phrase: "({} mg {} hours before leaves about {} mg at a {}-hour half-life)",
    values: () => {
      const [mg, h] = [c("LateDoses.swift", "medium", "mg"), c("LateDoses.swift", "medium", "withinH")];
      const half = c("CaffeineClearance.swift", "halfLifeHours");
      return [fmt(mg), fmt(h), fmt(Math.round(mg * 0.5 ** (h / half))), fmt(half)];
    },
    mustIn: "doc",
  },
  { phrase: "nicotine in the {} hours before", values: () => [fmt(c("Readiness.swift", "nicotineHours"))] },
  { phrase: "ml × ABV × {}; a Finnish standard drink is {} g", values: () => [fmt(c("Readiness.swift", "ethanolGPerMl")), fmt(c("Substances.swift", "standardDrinkG"))] },
  { phrase: "{} g or more in the {} hours before", values: () => [fmt(c("Readiness.swift", "alcoholG")), fmt(c("Readiness.swift", "alcoholHours"))] },
  { phrase: "{} g or more of alcohol in the {} hours before", values: () => [fmt(c("Readiness.swift", "alcoholG")), fmt(c("Readiness.swift", "alcoholHours"))] },
  { phrase: "the app uses {}.", values: () => [fmt(c("Bac.swift", "eliminationPerHour"))] },
  { phrase: "else {} hours after your last log", values: () => [fmt(c("NightsOut.swift", "autoEndHours"))] },
  { phrase: "A vape session is {} puffs", values: () => [fmt(c("Substances.swift", "vapeSessionPuffs"))] },
  { phrase: "back to the previous sleep (at most {} hours)", values: () => [fmt(c("NightSummary.swift", "wakingHours"))] },
  { phrase: "With {} or more vitamins, minerals or other nutrients", values: () => [fmt(c("MicroSums.swift", "coveredMin"))] },
  { phrase: "taken up evenly over {} minutes", values: () => [fmt(c("Bac.swift", "absorbMin"))], mustIn: "doc" },
  { phrase: "your weight × {} (male), {} (female)", values: () => [fmt(c("Bac.swift", "rMale")), fmt(c("Bac.swift", "rFemale"))], mustIn: "doc" },
  {
    phrase: "Forrest's formula: {} − {} × BMI for men, {} − {} × BMI for women",
    values: () => [
      fmt(c("Bac.swift", "forrestMale", "intercept")), fmt(c("Bac.swift", "forrestMale", "perBmi")),
      fmt(c("Bac.swift", "forrestFemale", "intercept")), fmt(c("Bac.swift", "forrestFemale", "perBmi")),
    ],
    mustIn: "doc",
  },
  // Bac.r's two examples to 2 decimals (docs/decisions.md 2026-12-08 step B's hand values).
  {
    phrase: "an 80 kg, 180 cm man {}; a 63 kg, 165 cm woman {}",
    values: () => {
      const r = (f: string, kg: number, m: number) => c("Bac.swift", f, "intercept") - c("Bac.swift", f, "perBmi") * (kg / m ** 2);
      return [fmt(Math.round(r("forrestMale", 80, 1.8) * 100) / 100), fmt(Math.round(r("forrestFemale", 63, 1.65) * 100) / 100)];
    },
    mustIn: "doc",
  },
  // The Sources list's basis lines (ScienceSources.swift; its doc copy is read here). A failure
  // here means a constant moved: check the sentence still matches its study before updating it.
  { phrase: "digesting food uses about {} % of the energy eaten", values: () => [fmt(c("EnergyLearning.swift", "tefShare") * 100)], mustIn: "doc" },
  { phrase: "Gym session calories: {} kcal/kg a leg set, {} other sets", values: () => [fmt(c("ActivityMinutes.swift", "gymKcalPerKgSet", "leg")), fmt(c("ActivityMinutes.swift", "gymKcalPerKgSet", "upper"))], mustIn: "doc" },
  { phrase: "A warm-up counts {} of a set", values: () => [fmt(c("ActivityMinutes.swift", "gymWarmupShare"))], mustIn: "doc" },
  { phrase: "Gym session limit and fallback: at most {} MET; {} MET with no sets", values: () => [fmt(c("ActivityMinutes.swift", "gymMaxMet")), fmt(c("ActivityMinutes.swift", "gymMinMet"))], mustIn: "doc" },
  { phrase: "Compendium of Physical Activities ({} MET, vigorous lifting); a session logged without sets counts as several exercises of 8 to 15 reps ({} MET)", values: () => [fmt(c("ActivityMinutes.swift", "gymMaxMet")), fmt(c("ActivityMinutes.swift", "gymMinMet"))], mustIn: "doc" },
  { phrase: "{} lies between", values: () => [half(c("ExerciseCatalog.swift", "pullBiceps"))], mustIn: "doc" },
  { phrase: "assume a working set stopped {} reps short of failure", values: () => [fmt(c("Strength.swift", "assumedRir"))], mustIn: "doc" },
  { phrase: "Strength rising by less than {} % a week", values: () => [fmt(c("Deload.swift", "stallPctPerWeek"))], mustIn: "doc" },
  { phrase: "The app's {}-week, {} % volume rule and the {}-week reminder", values: () => [fmt(c("Deload.swift", "recentWeeks")), fmt(c("Deload.swift", "highShare") * 100), fmt(c("Deload.swift", "longBlockWeeks"))], mustIn: "doc" },
  { phrase: "level off at about {} g per kg a day", values: () => [fmt(c("Nutrition.swift", "proteinDayGPerKg", "low"))], mustIn: "doc" },
  { phrase: "(Morton 2018); {} is the top of its range", values: () => [fmt(c("Nutrition.swift", "proteinDayGPerKg", "high"))], mustIn: "doc" },
  { phrase: "Spread over {}–{} meals of about {} g/kg", values: () => [fmt(c("Nutrition.swift", "proteinMealsPerDay", "low")), fmt(c("Nutrition.swift", "proteinMealsPerDay", "high")), fmt(c("Nutrition.swift", "proteinPerMealGPerKg"))], mustIn: "doc" },
  { phrase: "The length, {} days, is the app's choice", values: () => [fmt(c("Today.swift", "hrvAverageDays"))], mustIn: "doc" },
  { phrase: "so the app needs {} nights of the {}", values: () => [fmt(c("Today.swift", "hrvAverageMin")), fmt(c("Today.swift", "hrvAverageDays"))], mustIn: "doc" },
  // Gardiner 2023's cut-offs as the basis and Good to know state them.
  {
    phrase: "a coffee ({} mg) should be had at least {} hours before bed and a pre-workout serving ({} mg) at least {} hours",
    values: () => { const [lm, lh, mm, mh] = bigDose(); return [mm, mh, lm, lh]; },
    mustIn: "doc",
  },
  { phrase: "under {} mg is a caffeine-free night, {} mg or more late caffeine", values: () => [fmt(c("DoseResponse.swift", "normalMg", "free")), fmt(c("DoseResponse.swift", "normalMg", "night"))], mustIn: "doc" },
  { phrase: "Finland's standard drink is {} g of alcohol", values: () => [fmt(c("Substances.swift", "standardDrinkG"))], mustIn: "doc" },
  { phrase: "{} hours covers an evening's drinks", values: () => [fmt(c("Readiness.swift", "alcoholHours"))], mustIn: "doc" },
  { phrase: "an hour; {} is a good average for moderate drinkers", values: () => [fmt(c("Bac.swift", "eliminationPerHour"))], mustIn: "doc" },
  { phrase: "{} minutes fits drinks without food", values: () => [fmt(c("Bac.swift", "absorbMin"))], mustIn: "doc" },
  { phrase: "The estimate covers the first {} hours of sleep", values: () => [fmt(c("AlcoholSleep.swift", "windowHours"))], mustIn: "doc" },
  // Gardiner 2025's low dose, 0.5 g per kg, in the app's standard drinks for 70 kg.
  { phrase: "from a low dose, about {} drinks at 70 kg", values: () => [fmt(Math.round((0.5 * 70) / c("Substances.swift", "standardDrinkG")))] },
  { phrase: "0.5 g per kg: about {} drinks at 70 kg", values: () => [fmt(Math.round((0.5 * 70) / c("Substances.swift", "standardDrinkG")))], mustIn: "doc" },
  { phrase: "about {} Finnish standard drinks at 70 kg", values: () => [fmt(Math.round((0.5 * 70) / c("Substances.swift", "standardDrinkG")))], mustIn: "doc" },
  // The food day's start (docs/audit-one-constant-plan.md step 4). The last meal
  // time's :30 is the half-hour meal grid, not a constant: half an hour before the start.
  { phrase: "doesn't break it before the day ends at {}:00", values: () => [pad2(c("FoodDay.swift", "rolloverHours"))] },
  { phrase: "The food day rolls over at {}:00", values: () => [pad2(c("FoodDay.swift", "rolloverHours"))], mustIn: "doc" },
  { phrase: "Night out: activity from {}:00 until the night ended", values: () => [pad2(c("FoodDay.swift", "rolloverHours"))] },
  { phrase: "Oura's activity from {}:00 until the night ended", values: () => [pad2(c("FoodDay.swift", "rolloverHours"))] },
  { phrase: "Never later than {}:30, as the food day ends at {}:00", values: () => [pad2(c("FoodDay.swift", "rolloverHours") - 1), pad2(c("FoodDay.swift", "rolloverHours"))] },
  { phrase: "Never later than {}:30: the food day runs until {}:00", values: () => [pad2(c("FoodDay.swift", "rolloverHours") - 1), pad2(c("FoodDay.swift", "rolloverHours"))], mustIn: "doc" },
  { phrase: "which runs {}:00–{}:00 like Oura's activity day", values: () => [pad2(c("FoodDay.swift", "rolloverHours")), pad2(c("FoodDay.swift", "rolloverHours"))], mustIn: "doc" },
  { phrase: "(a food day runs from {}:00 to {}:00)", values: () => [pad2(c("FoodDay.swift", "rolloverHours")), pad2(c("FoodDay.swift", "rolloverHours"))], mustIn: "doc" },
  { phrase: "Oura's activity after {}:00, stays on the day", values: () => [pad2(c("FoodDay.swift", "rolloverHours"))], mustIn: "doc" },
  { phrase: "food after {}:00 moves back", values: () => [pad2(c("FoodDay.swift", "rolloverHours"))], mustIn: "doc" },
  { phrase: "every food day (from {}:00", values: () => [pad2(c("FoodDay.swift", "rolloverHours"))], mustIn: "doc" },
  { phrase: "(the food day ends at {}:00, or with a night out)", values: () => [pad2(c("FoodDay.swift", "rolloverHours"))], mustIn: "doc" },
  { phrase: "while they're 1 in {} or fewer", values: () => [fmt(1 / c("SleepRegularity.swift", "occasionalShare"))] },
  { phrase: "late on more than 1 in {} of your nights is your normal", values: () => [fmt(1 / c("Readiness.swift", "frequentShare"))] },
  { phrase: "late on more than 1 in {} of your last {} recorded nights", values: () => [fmt(1 / c("Readiness.swift", "frequentShare")), fmt(c("LateDoses.swift", "patternNights"))], mustIn: "doc" },
  { phrase: "late on more than 1 in {} of the {} recorded nights before", values: () => [fmt(1 / c("Readiness.swift", "frequentShare")), fmt(c("LateDoses.swift", "patternNights"))], mustIn: "doc" },
  { phrase: "late on under {} of the {} nights before", values: () => [word(c("NightReasons.swift", "aidShare")), fmt(c("LateDoses.swift", "patternNights"))], mustIn: "doc" },
  { phrase: "late on under {} of those nights", values: () => [word(c("NightReasons.swift", "aidShare"))], mustIn: "doc" },
  { phrase: "Muscles partly trained at {}, {} or {} set each", values: () => list("Muscles.swift", "shareSteps").map(half), mustIn: "doc" },
  { phrase: "change its share ({}, {}, {} or {})", values: () => [fmt(c("Muscles.swift", "fullShare")), ...list("Muscles.swift", "shareSteps").map(half)], mustIn: "doc" },
  { phrase: "a share ({}, {} or {}) for each it works indirectly", values: () => [...list("Muscles.swift", "shareSteps")].reverse().map(half), mustIn: "doc" },
  { phrase: "a back squat {} for glutes", values: () => [half(c("ExerciseCatalog.swift", "squatGlutes"))], mustIn: "doc" },
  { phrase: "your last {} nights not left out, same device", values: () => [fmt(c("NightOutcomes.swift", "baselineNights"))] },
  { phrase: "starting at {} hours", values: () => [fmt(c("AffectsSleep.swift", "defaultLateHours"))], mustIn: "doc" },
  { phrase: "in hours before sleep, starting at {}", values: () => [fmt(c("AffectsSleep.swift", "defaultLateHours"))], mustIn: "doc" },
  { phrase: "(the standard deviation over the last {} nights)", values: () => [fmt(c("SleepRegularity.swift", "windowDays"))], mustIn: "doc" },
  { phrase: "as for a session under {} minutes", values: () => [fmt(c("ActivityMinutes.swift", "gymMinMinutes"))], mustIn: "doc" },
  {
    phrase: "food is logged on {} of the {} days and the weigh-ins are at least {} days apart; it uses every such check in the last {} days",
    values: () => {
      const days = c("EnergyLearning.swift", "windowDays");
      return [fmt(Math.ceil(c("Energy.swift", "minCoverage") * days)), fmt(days), fmt(c("Energy.swift", "minSpanDays")), fmt(c("EnergyLearning.swift", "learnDays"))];
    },
    mustIn: "doc",
  },
  { phrase: "never more than {} kcal in a week", values: () => [fmt(c("EnergyLearning.swift", "maxStep"))], mustIn: "doc" },
  { phrase: "syncs, the first time from the last {} days", values: () => [fmt(c("WatchImport.swift", "firstDays"))], mustIn: "doc" },
  { phrase: "make up at least {} % of the mix's weight", values: () => [fmt(c("FoodMix.swift", "share") * 100)], mustIn: "doc" },
  { phrase: "under the same {} % rule", values: () => [fmt(c("FoodMix.swift", "share") * 100)], mustIn: "doc" },
  { phrase: "or {} kcal per gram of alcohol", values: () => [fmt(c("Nutrition.swift", "alcoholKcalPerG"))], mustIn: "doc" },
  { phrase: "(reps in reserve; {} when last time had none)", values: () => [fmt(c("SessionSets.swift", "defaultRir"))], mustIn: "doc" },
  { phrase: "One left {} h untouched ends at its last change", values: () => [fmt(c("WatchGymForgotten.swift", "forgottenAfterMinutes") / 60)] },
  { phrase: "A workout left {} h untouched", values: () => [fmt(c("WatchGymForgotten.swift", "forgottenAfterMinutes") / 60)], mustIn: "doc" },
  { phrase: "ended by itself after {} h untouched", values: () => [fmt(c("WatchGymForgotten.swift", "forgottenAfterMinutes") / 60)], mustIn: "doc" },
  { phrase: "red for calories when more than {} % over", values: () => [fmt((c("OverTarget.swift", "factor") - 1) * 100)] },
];

const NUMBER = "([0-9]+(?:[.,][0-9]+)?|¼|½|¾|half)";
const pattern = (phrase: string) =>
  new RegExp(phrase.split("{}").map((s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join(NUMBER), "g");

describe("numbers stated in How the app works", () => {
  const texts = { how: readFileSync(HOW_TEXT, "utf8"), doc: readFileSync(FULL_DOC, "utf8") };

  for (const e of E) {
    it(e.phrase, () => {
      const want = e.values();
      const where = e.mustIn ?? "how";
      for (const [name, text] of Object.entries(texts)) {
        const found = [...text.matchAll(pattern(e.phrase))].map((m) => m.slice(1));
        if (name === where) expect(found.length, `${name}: "${e.phrase}" not found`).toBeGreaterThan(0);
        for (const got of found) expect(got, `${name}: "${e.phrase}"`).toEqual(want);
      }
    });
  }
});
