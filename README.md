# Specimen

[![CI](https://github.com/rashjelt/specimen_public_demo/actions/workflows/ci.yml/badge.svg)](https://github.com/rashjelt/specimen_public_demo/actions/workflows/ci.yml)

An iOS app for data-driven human optimization. It aims to make logging, tracking, and analysis as effortless as possible, so your attention and time goes to what actually matters.

Training, nutrition, sleep, and recovery usually live in separate apps that only see their own slice of data. Specimen stores strength training, 33 micronutrients, body weight, blood pressure, progress photos, supplements, caffeine, alcohol, nicotine, and Oura Ring data in a single local database. Instead of viewing metrics in isolation, you see how caffeine, meal timing, and training volume line up with your sleep, HRV, and body composition.

Built with Swift, SwiftUI, local SQLite (GRDB), HealthKit, Oura API, and an optional Supabase backend.

**Status:** Early development. Not yet on the App Store and still changing frequently. This repository is published in snapshots without commit-by-commit history.

## What Specimen fixes

| Common problem | How Specimen handles it |
| --- | --- |
| **Wearables miscount lifting.** A 2026 lab test found smartwatches overestimated strength training expenditure by up to 116%. | Calculates gym calories from your logged sets and body weight using published metabolic data instead of wrist-based estimates. |
| **Micronutrient tracking is either slow or inaccurate.** Most apps omit micronutrients or rely on incomplete crowdsourced entries. | Instant barcode lookup (Open Food Facts) plus one-tap matching against three open food tables (Fineli, Matvaretabellen, USDA) to track 33 micronutrients, with source attribution on every value. |
| **Recovery scores and training logs ignore each other, and neither knows about a night out.** | The deload check reads training volume, strength trends, and HRV together while automatically excluding Nights Out from fatigue signals. |

## Why one database

Because every domain shares one schema on the device, features can cross-reference your data directly:

| Feature | Data combined |
| --- | --- |
| **Adaptive calorie goal** *(Today, Food)* | Resting energy from profile and weight trend, daily Oura activity, and a weekly Kalman filter (run every Sunday) that corrects the formula against prior weeks of food logs and weigh-ins |
| **Set-based gym calories** *(Gym)* | Logged sets per muscle group and body weight, replacing inflated watch estimates |
| **Fractional hypertrophy and deload check** *(Gym, Insights)* | Hard sets per muscle (crediting indirect muscles fractionally), strength trends, and overnight HRV, with Nights Out excluded |
| **Context-aware meal suggestions** *(Food)* | Typical evening Oura activity, sleep schedule, food logged so far, daily protein target, and saved meals |
| **Substances vs. sleep** *(Insights)* | Caffeine (modeled via its ~4-hour half-life), alcohol, nicotine, and supplements correlated with HRV, resting heart rate, deep sleep, and REM sleep |
| **Last meal vs. sleep** *(Insights)* | Eating window and final meal timestamp correlated with the following night's sleep and HRV |
| **Nutrient gaps** *(Insights)* | Logged intake compared against Nordic Nutrition Recommendations for your age and sex |

## Features

* **Today:** Remaining calorie target, protein intake, last night's sleep, scheduled supplements, and active streaks at a glance.
* **Gym (iPhone and Apple Watch):** Workout templates, ~90 built-in movements grouped by equipment, sets with reps in reserve (RIR), a wrist-tap rest timer, and per-muscle volume using fractional set credit for secondary muscles. The Apple Watch app runs completely phone-free.
* **Food and micronutrients:** Log ingredients and recipes by weight, scan barcodes via Open Food Facts, or enter mixed products. One tap fills missing label micronutrients from Fineli, Matvaretabellen, and USDA, with every nutrient showing its source.
* **Substances and Night Out mode:** Track scheduled supplements and medications, model remaining caffeine at bedtime, and use one-tap **Night Out mode** for drinks, nicotine, and caffeine. The night closes automatically when your wearable detects sleep onset and summarizes the night's sleep, HRV, and recovery the next morning.
* **Sleep and recovery:** Reads sleep stages, HRV, and readiness from the Oura Ring, chosen for its consumer-grade accuracy in sleep staging and overnight HRV.
* **Body:** Smoothed weight trend, blood pressure (off by default), and private progress photos.
* **Built for real life:** Skip logging meals or caffeine for a day or a week without breaking anything. Unlogged days are excluded from analytics, and the app never nags you about streaks.
* **No black boxes:** Every calculated number includes an in-app breakdown of its inputs, formula, and underlying study or guideline. Full methodology lives in `docs/how-the-app-works.md`.

## Storage, sync, and data safety

Specimen is designed so your health data stays fast, intact, and under your control:

* **Local-only by default:** All data lives in a single SQLite database (via GRDB) on your iPhone. Views read strictly from local storage and every tap saves immediately, online or offline. No account is required.
* **Raw inputs, atomic writes:** Amounts and timestamps are stored verbatim, never rounded, clamped, or overwritten. Derived metrics are computed at read time so future features can use the original records. Invalid values are rejected at the schema layer, and failed writes never save partially or display as saved.
* **Phone and Watch sync:** The iPhone pushes workout templates along with your previous session's weights and reps to the Apple Watch. Completed workouts remain queued on the Watch until the iPhone confirms receipt, preventing lost sessions when training without your phone.
* **Optional account and end-to-end encrypted backup:** Creating an account adds cloud backup and Oura Ring integration. Cloud backups are end-to-end encrypted on-device before upload; the server stores an opaque file it cannot read. Oura data flows directly from Oura to your phone.
* **Safe migrations and verified restores:** Before any schema update, the app copies the existing database. Before restoring a backup, it validates the archive against a spare copy so a failed step never overwrites live data.
* **Portable exports and full deletion:** Export and restore backup files directly through Apple Files with no account needed. `Delete all my data` permanently wipes both the device and the server.
* **Apple Health:** Writes blood pressure and nutrition data to HealthKit and stores Apple Watch workouts and readings for future features.
* **Private media and strict access:** Row-level security (RLS) is enforced on every Postgres table, no secrets are committed to the repository, and progress photos live in a private bucket behind short-lived URLs.

## Design principles

* **Less, but better (Dieter Rams's ten principles):** Built on native UI components with one pattern per job, with no extra tabs, toggles, or decorative chrome. A label never claims more precision than the number behind it.
* **Trends over single readings:** Weight, calorie needs, and recovery are presented as smoothed baselines rather than noisy day-to-day spikes.
* **Evidence for every number:** Every threshold and formula rests on published studies reviewed before selection.

## Architecture

```text
iPhone (Specimen)                       Supabase (optional)
  SwiftUI       UI layer                  Postgres + row-level security
  HealthCore    pure logic, unit tested   Auth (email and password)
  HealthData    GRDB SQLite, Oura sync,   Storage (E2EE backups, private photos)
                encrypted backups         Edge Function "oura" (Deno):
  AppleHealth   HealthKit integration       Oura OAuth and token refresh

Apple Watch     standalone gym logging; reuses HealthCore; HealthKit workouts
```

* **Modular Swift codebase:** Split into four distinct layers: UI screens, `HealthData` (GRDB persistence, backups, Oura fetch), `HealthCore` (pure calculation logic), and `AppleHealth` (HealthKit bridge).
* **Pure, tested domain logic:** All calculations (Kalman calorie goal, fractional set volume, strength estimates, sleep/substance regressions, micronutrient fallbacks) live in `HealthCore` with unit tests, including fixtures verified against the earlier web version. The Watch app reuses this module directly.
* **Server-side Oura OAuth:** A single Deno Edge Function handles OAuth and token refresh so the client secret and refresh token never touch the device. While open, the iPhone polls Oura directly once per minute.
* **Single schema source:** Supabase CLI migrations define the schema, with SQL tests running in PGlite. A script ported the initial constraints, keys, and triggers into the phone's SQLite database; local migrations manage updates from there.
* **CI:** GitHub Actions runs type-checking, TypeScript tests, and SQL tests. Swift tests run locally on macOS.

Specimen started as a Next.js web app in October 2026 and was ported to native SwiftUI in November 2026, after which the web app was removed.

## How it was built

I designed the app, use it every day, and make the product and science calls. Claude Code writes the implementation from written plans:

* **Spec-driven development:** Every feature starts as a written spec with open questions. Claude Code drafts an implementation plan with options for each part of the build, and I approve the plan before any code is written.
* **Explicit UI control:** Layout, wording, and visual choices are surfaced as discrete questions with suggested defaults, grounded in UX research and verified by hand.
* **Scoped branches:** One feature or topic per session on its own branch to keep changes easy to follow.
* **Science and decision tracking:** A multi-model research workflow finds and cross-checks primary studies; I read the evidence and make the call. Every constant or rule grounded in a study, method, or personal judgment is tagged in code with its decision date, and every merge lists all added, changed, or removed tags.
* **Testing and cross-model review:** Custom hooks, automated tests, and independent multi-model reviews across Claude Code and Antigravity check plans and non-copy diffs before merge. Daily use alongside a background in human biology catches physiological edge cases that tests alone miss.

## Repository

| Path | Contents |
| --- | --- |
| `ios/` | iPhone app, Apple Watch app, and Swift packages (`HealthCore`, `HealthData`, `AppleHealth`) |
| `supabase/` | Database migrations, SQL tests, and the `oura` Edge Function entry point |
| `lib/` | Plain TypeScript logic for the Oura function, tested with Vitest |
| `scripts/` | Food table build scripts, schema generator, and documentation checks |
| `data/` | Bundled food database extracts and food profiles |
| `docs/` | Architecture notes, methodology (`how-the-app-works.md`), nutrition data, exercise list, and Oura setup |

## Running locally

### Prerequisites

* Node.js (version specified in `.nvmrc`)
* Supabase CLI (installed as a dev dependency)
* Xcode 27.2 (targets iOS 26 and watchOS 26)

### Run tests

```bash
npm install
npm run typecheck && npm test
cd ios/Packages/HealthModules && swift test
```

### Run the demo app

Open `ios/HealthApp.xcodeproj` in Xcode, select the `Health` scheme and an iPhone Simulator, and press **Run**. No `Secrets.xcconfig` or Apple Developer team is required. Out of the box, the app runs in demo mode with one year of synthetic data and no Apple Watch sync.

### Run with your own data

1. Copy `ios/Config/Secrets.example.xcconfig` to `ios/Config/Secrets.xcconfig` and fill in your Supabase host, anon key, and Apple Developer team ID.
2. Apply the database migrations to your Supabase project (see `supabase/README.md`).
3. For Oura sync, register an Oura API application and configure the Edge Function secrets.
4. To install on a physical iPhone, replace `HEALTH_BUNDLE_ID` in `ios/Config/App.xcconfig` with your own bundle identifier.
