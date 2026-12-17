# Specimen

[![CI](https://github.com/rashjelt/specimen_public_demo/actions/workflows/ci.yml/badge.svg)](https://github.com/rashjelt/specimen_public_demo/actions/workflows/ci.yml)

**Your training, food, sleep and recovery in one iPhone app, read against each other.**

Specimen is a personal health app written in Swift and SwiftUI on a Supabase backend. Strength
training, food down to the micronutrients, body weight and blood pressure, progress photos,
supplements, caffeine, alcohol and nicotine, and sleep and recovery from an Oura ring all live in
one place, so you read the numbers against each other instead of one at a time.

Status: an early version, it is not on the App Store yet, and it still changes a lot. This
repository is updated in snapshots, so it has no commit-by-commit history.

## Why one app

Training, food, sleep and body weight usually live in separate apps, each seeing only its own
slice. In Specimen they share one database, so a feature can draw on all of them:

| Feature | What it combines |
|---|---|
| **A calorie goal that learns** (Today, Food) | Resting energy from the profile and weight trend, the ring's activity that day, and a correction learned from food logs and the weight trend |
| **Gym calories from your sets** (Gym) | The workout log (sets per muscle, body weight) in place of the watch's estimate, which counts lifting at about twice its measured cost |
| **Meal suggestions that fit the day** (Food) | The ring's usual evening activity, sleep times, the day's food so far, the protein target and your own saved meals |
| **Last meal and sleep** (Insights) | Meal times and the next night's sleep and heart rate variability (HRV) |
| **A deload check** (Insights, Gym) | Training volume, the strength trend and HRV |
| **Substances and sleep** (Insights) | Caffeine, alcohol, nicotine and supplements against your own sleep numbers |
| **Nutrient gaps** (Insights) | Food logs against the Nordic Nutrition Recommendations for your sex and age |

## What it does

- **Today, at a glance:** the calorie goal and what is left of it, protein, last night's sleep, the
  day's supplements, streaks.
- **Gym, from phone or wrist:** workout templates, a built-in list of about 90 movements by
  equipment, sets with reps in reserve, a rest timer, strength and training volume per muscle. An
  Apple Watch app logs the whole workout with the phone left at home.
- **Food, down to the micronutrients:** ingredients and meals logged by weight, barcode lookup in
  Open Food Facts, mixed products. When a label doesn't print its micronutrients, three open food
  tables (Fineli, Matvaretabellen, USDA) fill them in. Each value shows where it came from.
- **Substances, on your schedule:** supplements and medications on a schedule,
  caffeine with its half-life, and an optional Night Out mode for alcohol and nicotine that ends
  the night when you fall asleep and summarises it the next morning.
- **Body:** the weight trend, blood pressure (off by default), and private progress photos.
- **Insights, from your own data:** maintenance calories, sleep regularity, how substances and
  meal timing relate to sleep, training volume, nutrient gaps.
- **No black boxes:** every number explains in the app, in short, where it comes from and what it
  feeds; the full detail is in `docs/how-the-app-works.md`.
- **Apple Health:** blood pressure and food written to it; Apple Watch workouts and readings saved
  for later features.
- **Your data stays yours:** on the phone, account optional; a sealed cloud backup with one,
  backup files in Files, restore from either, Delete all my data.

## Design rules

- **Less, but better (Dieter Rams's ten principles):** one pattern per job, no extra tabs,
  switches or screens; a label never claims more than the number behind it.
- **What you log is saved exactly as entered:** amounts and times are never rounded, clamped or
  replaced; derived numbers are worked out when read, so later features can use the raw data.
- **Trends over single numbers:** weight, calories and recovery are shown as smoothed trends
  against your own baseline.
- **Evidence for every number:** each threshold or formula rests on published studies, which were
  researched and weighed before I chose the value.
- **Offline first:** every tap saves on the phone at once, online or not; a failure is never shown
  as saved.
- **Private by default:** row level security on every table, no secrets in the repository, photos
  in a private bucket behind short-lived links.

## How it is built

```
iPhone (Specimen)               Supabase
  SwiftUI screens                   Postgres + row level security
  HealthCore  pure logic, tested    Auth (email and password)
  HealthData  GRDB database, the    Storage (backups)
              Oura fetch, backups   Edge Function "oura" (Deno):
  AppleHealth the phone's HealthKit the Oura sign-in
Apple Watch   gym logging; its HealthKit code records the workout
```

- **The data lives on the phone.** HealthData keeps it in a local SQLite database (GRDB) with the
  server schema's checks, keys and triggers. Screens read only from it and saves are done there at
  once, so a tap never waits for the network; the phone fetches Oura's data itself.
- **Logic in pure functions.** Everything that calculates (calorie goal, strength estimates, sleep
  and substance analyses, the food tables fill) lives in HealthCore with unit tests, many of them
  fixtures checked against the earlier web version's results.
- **Oura's sign-in on the server.** One Supabase Edge Function runs the OAuth flow and token
  refresh, so the client secret and refresh token never reach the phone, which reads Oura itself
  every minute while open.
- **One database schema.** Supabase CLI migrations define it and tests run the SQL in PGlite; a
  script copied its checks, keys and triggers into the phone's database once, and the phone's own
  migrations keep it from there.
- **CI** (GitHub Actions): typecheck, TypeScript and SQL tests; the Swift tests run on the Mac.

The app started as a Next.js web app (October 2026) and was ported to native SwiftUI in November
2026; the web app was then removed.

## How it was made

I use the app every day and decide what it does. Claude Code (Anthropic) wrote the code from plans
I approved:

- **Plan first:** every feature starts as a written plan with its open questions; I answer them
  and approve the plan before anything is built.
- **My call on what you see:** visible choices (layout, wording, colours) come to me as questions,
  each with a suggested default.
- **One thing at a time:** one subject or feature per session, each on its own branch, so I keep
  control of every change.
- **Science I decide:** Claude researches the primary studies and lays out options; I make the
  call. Every number in the code resting on a study, a method or my choice is marked with the date
  of that decision; each merge lists every mark it changes, removes or adds, and the reviewer checks it.
- **Independent review:** a reviewer agent checks each plan, and each change except copy edits
  before it merges.

## Repository

| Path | What |
|---|---|
| `ios/` | The iPhone app, the Watch app and their Swift package (HealthCore, HealthData, AppleHealth) |
| `supabase/` | Migrations, SQL tests, the `oura` Edge Function's entry |
| `lib/` | The Oura function's logic, plain TypeScript tested with Vitest |
| `scripts/` | The food tables build, the schema generator, doc checks |
| `data/` | Food table extracts and food profiles bundled into the app |
| `docs/` | Architecture, how the app works, nutrition data, the exercise list, Oura setup |

## Running it

Needs Node (see `.nvmrc`), the Supabase CLI (a dev dependency) and Xcode
27.2, which the project is built with (the app needs iOS 26, its Watch app watchOS 26).

```bash
npm install
npm run typecheck && npm test
cd ios/Packages/HealthModules && swift test
```

To run the demo: open `ios/HealthApp.xcodeproj` in Xcode, pick the Health scheme and an iPhone
Simulator, and press Run. No `Secrets.xcconfig` or Apple team is needed: built as it is, the app is
the demo only, a year of made-up data, nothing sent to a Watch. For your own data it needs your
Supabase project: copy `ios/Config/Secrets.example.xcconfig` to `Secrets.xcconfig` (host, anon key, Apple
team), apply the migrations (`supabase/README.md`). Oura needs your own Oura API app and the function's secrets.

A build for a real iPhone needs your own bundle id in place of `HEALTH_BUNDLE_ID` in `ios/Config/App.xcconfig`.
