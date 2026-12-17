# Architecture

How Specimen, its database and the Oura Edge Function work now, and the
invariants a change must keep (at most 400 lines).
`HealthCore/`, `HealthData/`: `ios/Packages/HealthModules/Sources/`; `Views/`: `ios/HealthApp/Views/`.

## Layout and build

- `ios/HealthApp.xcodeproj`: "Health" (iOS 26, `ios/HealthApp/`) and "HealthWatch" (watchOS 26, embedded,
  `ios/HealthWatch/`, HealthCore and its own HealthKit code, `WorkoutRun.swift`), which embeds "HealthWatchWidgets"
  (`ios/HealthWatchWidgets/`: the watch-face launcher, WidgetKit only, no data); settings `ios/Config/`;
  `ios/Packages/HealthModules`: HealthCore (pure logic), HealthData (GRDB, saves, the Oura pull, backups), AppleHealth (the phone's HealthKit code).
- Commands: `README.md` "Running it". "Specimen" is only the shown name; the target, bundle id
  `fi.rashjelt.health`, Apple Health ids `keho.…` keep old names. Debug variables `SPECIMEN_*`
  (`_SUPABASE_URL`, `_KEY`: local), `HEALTH_WATCH_DEMO`.

## Auth and security

- Supabase Auth, email and password; sign-ups off. The account is optional: the first screen
  (`Views/SignInView.swift`, only in a build with server settings) offers it, none (`NoAccount`) or the demo. `SupabaseRemote`
  (`HealthData/`) sends requests with its token.
- RLS on every table, own rows only; `user_id` defaults to `auth.uid()`. The server's multi-statement
  write functions (`save_food`, `settle_night`, …, PGlite-tested) stay; the phone calls none ("Writes").
- The service-role key lives only in the Edge Function. Private buckets: `progress-photos` (read
  through signed URLs), `backups` (sealed files).
- History by trigger, server and phone: `keep_version()` copies old `foods` and
  `intake_products` rows to `_history`; `keep_history()` new `profile`, `nutrition_targets`.

## The local database and sync

- `LocalDatabase` (`HealthData/LocalDatabase.swift`): GRDB at `Application Support/Phone/
  health.sqlite` (an old `Users/<id>/` moved there once, `moveOffAccount`), data protection on,
  kept on sign-out; the demo's in `Users/<demo id>/`. Columns kept by hand in
  `Mirror/MirrorSchema.swift`; phone-only tables start with `local_` (`local_meta`,
  `local_apple_health`, `local_watch_*`, `local_day_marks`), registered in `LocalDatabase.migrator`.
- Since local-first step 5 the phone pulls no rows from the server's tables (the server's
  `sync_pull` and its stamps are still there, unused by the phone). Two downloads come once each
  (`HealthData/ServerDownloads.swift`): the label history tables (`history`, retried on each
  open until done, each row under the phone's owner id) and Oura's archive (`ouraArchive`: `oura_documents` by (kind, oura_id), 200 a
  page, `INSERT OR IGNORE` so the phone's own records win, resumed from `oura_archive_after` in
  `local_meta`, done at `oura_archive_done`).
- `UserSession.sync()` (`ios/HealthApp/UserSession.swift`), on open and back in the app: the label
  history, the server's Oura connection (`checkOuraConnection` adds or removes the phone's
  `oura_connection` row), the archive in the background, `fetchOura`, then `afterSave`.

## Writes

- Since local-first step 3 there is no outbox: a save is one transaction on the phone's database,
  done when it commits, online or not (times and JSON through `Stored`; nothing is sent, photos stay).
  An action over several tables runs each one's body (`static func …(_ db: Database, …)` in its
  `*Writes.swift`) in one `writer.write`, most in `HealthData/JointWrites.swift`: never half saved.
- The server's rules are in the phone's tables (`PhoneRulesMigration`, `Mirror/MirrorRules.swift`,
  made once by `scripts/phone-rules.mts` from PGlite's catalog): its checks (timestamps compared
  as times, a few translated by hand, no column-type limits), foreign keys (deferred to the
  commit) and unique keys; and its five triggers as SQLite triggers (`deleted_at`, the label
  history, re-made later to save `half_life_hours` and `sleep_effect` too, `profile`/`nutrition_targets`
  history, skip names, freezing a workout's exercises). A save the rules refuse throws and nothing changes.
- Saves left in the outbox at the update were put back as Discard did and listed
  once (`UndoneSaves`, the Not saved card until OK). The 90-day purge of deleted
  substance items runs on the phone at each open (`purgeDeleted`), not the server.
- `PhoneWritesTests` runs every save kind (`WriteCases.swift`) and checks its rows against
  `PhoneWritesGolden.swift` (from step 1, the server's results; `PHONE_WRITES_WRITE=<path>` re-records).
- `UserSession.write` (main thread; `afterSave` 600 ms later: nights settle, a
  backup soon, Apple Health, the Watch), `saveSoon` (1.5 s), `writeOffMain` (ticks, workout deletes), `keep`;
  `save`/`saveOffMain` give a screen its red line's text (Debug: `SPECIMEN_FAIL_SAVES` fails them).
- Saved exactly as entered: a bad value is refused before saving (`FoodChecks`, `TrainChecks`,
  `HealthCore/LoggedInput.swift`), never rounded or clamped; a form shows it rounded and keeps it behind
  the field (`ReadBack`, `LabelReadBack`, a set's `SetRow.savedKg`), so a resave keeps it; the logged moment is `created_at`.

## Backups, restore and delete all

- Pre-change copies: `Phone/Pre-change copies/` (newest 3, `LocalDatabase.migrate`).
- Cloud (`HealthData/Backup/`): the database, LZFSE, AES-GCM (key in the synced Keychain, `BackupKey`), upserted to
  `backups/<account>/backup` a minute after a save and on leaving (`Backups.swift`) once the phone backs up to that
  account (`cloudOwner`), paced by `HealthCore/CloudPace.swift`: no row changed outside `local_meta` since the last good backup (`DatabaseChanges`,
  `cloudMark`) does nothing; sealed only if the hash changed; within 30 min (`cloudGap`) of the last upload's start the timer waits and a leave
  hands the upload to the background session for the gap's end (`earliestBeginDate`, `CloudBackup.answered`; a newer upload cancels
  it); a failure and Try again skip the gap. Local file: database and `Photos/` as an Apple Archive, no account needed. Owner id `local_meta.owner`, never rewritten.
- `Restore.swift`: checked on a scratch copy (opens, `integrity_check`, no unknown migration); the database kept as
  `Before restore.sqlite`, photos added, then SQLite's backup API copies it into the open pool last (a throw replaces nothing).
- Signing in (`ios/HealthApp/AccountFlow.swift`): no backup, the phone's goes up;
  an empty phone gets it (Keychain key, else the recovery code); else the question.
- `DeleteAll.swift`: backups paused, token kept in the Keychain, `delete-account` retried; a refused renewal asks
  `account-gone`. Then downloads awaited, `Phone/`, `Users/`, upload cache, Keychain, settings, the Watch (`erasedAt`, "The Watch app's link"); a folder left is said.

## Demo mode

- A build with no server settings is the demo only (`AppStart`, `demoOnly`; `SPECIMEN_NO_SERVER`): no first screen, no Leave, nothing to the Watch. Else "Try out a demo of the app" (kept until Leave, `DemoStart`; Settings →
  Developer's isn't, `enterDemo`, and Leave reopens the data) or `SPECIMEN_DEMO`
  makes a made-up woman's year (`DemoProfile.woman`, no progress photos) through the app's
  writes (`HealthData/Demo/`); `UserSession(demo:)`: no account, Apple Health, Oura, reminders, backups.

## Database migrations

- Server steps: Supabase CLI migrations (`supabase/README.md`). The phone's database is where the data lives, so its
  tables change only through a new registered GRDB migration (`ADD COLUMN`, a new `CREATE
  TABLE`; a new check or key is a rebuild as `PhoneRulesMigration` does), with its line in the
  hand-kept `MirrorSchema`; `MirrorMigrationTests` fails until the two match. Never edit a
  registered migration. Each change runs after a pre-change copy; one that fails rolls back,
  keeps the copy and opens on its message. A database that won't open shows "The app couldn't open its data." with Try again; a sign-in says it under its form (`AppStart.afterOpenFailure`, `openFailed` in `AccountFlow`).

## The Oura Edge Function

- `supabase/functions/oura/index.ts` (Deno) hands each request with a service-role client to
  `handle` in `lib/oura/edge.ts`. `verify_jwt = false`. Specimen's token: `connect`, `status`, `disconnect` (500
  unless both rows went), `token` (404, 409 reconnect), `delete-account` (`account.ts`: Oura, files, `deleted_records`,
  the user last; `sync_deleted` writes no tombstone for a gone user). `account-gone` checks an expired token itself
  (ES256 by JWKS `kid`, aud `authenticated`, ≤ 30 days): `{ gone }`, true only on `user_not_found`. `callback`: a
  one-time OAuth state. A 500 says only `SERVER_ERROR` (detail logged). The server fetches no Oura since local-first step 5; its old `oura_documents` stays until local-first step 6.
- `lib/oura/*` import with `.ts` endings, read settings through `env.ts`, use Web Crypto.
  Secrets: `OURA_CLIENT_ID`, `OURA_CLIENT_SECRET`, `OURA_TOKEN_KEY`. Tokens (`connection.ts`)
  stored encrypted (`token-crypto.ts`: AES-GCM, bound to user and column); a lost key means
  reconnecting. `getAccessToken` (`tokens.ts`) refreshes under a lease, saving by a swap on the
  stored text.

## The phone's Oura fetch

- `HealthData/OuraRemote.swift` (Connect by `ASWebAuthenticationSession`, then the phone's own
  `oura_connection` row). `OuraFetch.run` on open, back in the app, every 60 s and on Sync now
  (14 days), skipped under 45 s (`oura_fetched_at` in `local_meta`, so readouts aren't re-read
  each minute): the server's `token`, then Oura's API v2.
- Window (`HealthCore/OuraDocuments.fetchDays`): 120 days until `activity_backfill_at`, else
  from the last fetch's day, at least 3. Oura's day runs 04:00–04:00; `sleep` from the day
  before. `HealthCore/OuraMap.swift` makes `oura_daily` and source-`oura` `runs`/`workouts`
  (`OuraStore`, written only when changed, wear time and half hours as sent).
- Every record as sent in `oura_documents` (every 30 min), and a 30-day history chunk per fetch
  back to the ring's first day. Errors in `oura_connection.last_error` (Settings → Oura);
  offline records nothing; the server's "not connected" removes the phone's row.

## Apple Health and the Watch

- `AppleHealth` target: `connect()` asks to write and read; `writeChanges()` then `importWatch()` end each sync.
- Writing: blood pressure, food (macros and 33 micronutrients) and caffeine and supplement
  intakes (`HealthCore/AppleHealthMap.swift`, ids `keho.<kind>.<id>.<Type>`);
  `AppleHealthLedger.changes` diffs by fingerprint against `local_apple_health`, deletes last.
- Reading the Watch (device model starting "Watch"): workouts, VO2 max, breathing rate,
  sleeping wrist temperature, one anchored query per type from `watch_from`; an anchor is saved
  only after the phone saved the rows. `HealthCore/WatchImport.swift` applies the rules (runs
  100 m–100 km to `runs`, 1 min–24 h, HR 30–230). `storeWatch` (`HealthData/WatchData.swift`)
  upserts on the Apple Health id into `workouts`, `runs`, `watch_readings` on the phone,
  offline too, and deletes ids Specimen saved. Nothing counts Watch workouts; they show no kcal.
- **The Watch app's link** (WatchConnectivity; `ios/HealthApp/WatchLink.swift`,
  `ios/HealthWatch/PhoneLink.swift`; payloads JSON under one key, `HealthCore/WatchGymLink.swift`):
  the phone sends the snapshot (`watchGymSnapshot`: templates last used first, every exercise with
  last time's working sets, none from a running workout) by `updateApplicationContext` after
  `afterSave` when it changed, or unchanged when a Watch without one asks (`needSnapshot`: a
  reinstalled Watch app loses its copy while the phone's context keeps it). Copies, replies and
  that request go by `sendMessage` in reach, else (or on failure) by `transferUserInfo`, an older
  copy still queued cancelled. The Watch keeps the snapshot and every workout the phone hasn't
  confirmed (`pending`) in `Application Support/Watch/` (`WatchStore`, written before a change
  shows; read back one workout at a time, `HealthCore/WatchKept.swift`: a file with one it can't decode is copied whole to `workouts-unreadable-<time>.json` before the next save, never over another, and one that can't be read stops saves for that run), sending (or asking) again at launch, in reach, on a snapshot and at the front; a phone
  copy marked deleted ends that (`WatchGym.takePhoneCopy`); no demo data. Devices: `WatchAppStatus`. Delete all keeps its time (`erasedAt`, UserDefaults, not reset by it) in every context, first in one alone so the erased snapshot goes; the Watch drops the snapshot made and the workouts begun before it, a running one ended (`receiveErased`, `WatchGym.erasedIds`), and keeps no file when nothing is left.
- The phone applies a copy (`applyWatchWorkout`, `HealthData/WatchGymData.swift`) in one
  transaction: merged per set by change time with its own (`WatchGym.merge`, the receiver's on
  a tie), refused with the reason (`checkSets`, `saveSessionSets`' range checks; a deleted
  exercise; a bad new one) with nothing saved, else saved by `replaceSets`; Done with no set removes it. Exercises made on the Watch (`newExercises`, left out of `sameContent`: the phone's copy never carries them) are checked by the form's rules and made with `createExercise`'s insert once each, so one deleted here stays deleted (`HealthData/WatchGymExercises.swift`, `local_watch_made_exercises`). Answers:
  applied, merged, refused, refused as erased (begun before Delete all, not in this database: `phoneRefusesAsErased`; the reply's `erased` makes the Watch clear it, no red row), not ready (first screen, demo, a failed write). A copy the phone can't decode is refused by the id sent beside it (`WatchReply.phoneTooOld`), and the Watch keeps sending it. Delete is final.
- `local_watch_workouts` (state, list and Done times, `applied_at`, `phone_changed`) and
  `local_watch_sets` (each set's change time, removals, the Watch's empty rows), times REAL
  seconds since 2001 so they come back exact. A phone save to a Watch workout marks only the
  sets it changed, keeps those its screen never showed or the Watch changed after it last took
  in (`WatchSeen`, each set's `applied_at`); an empty Watch row the screen showed and no longer has is marked removed (`WatchSeen.onScreen`); the open screen opens with the Watch's own empty
  rows (`planned`, `WatchGym.screenRows`), takes in the merged rows when `applied_at` moves
  (`WatchGym.takeIn`) and never deletes a running one as empty, nor does the day-old cleanup
  (`deleteEmptySessions`). Refusal reasons read after the Watch's colon (`afterColon`).
- Screens: `ios/HealthWatch/Views/`, only calling `WatchModel`, each with its own top row
  (`WatchTopBar`, the system's bar hidden); a set's numbers before Log set are the screen's draft
  (`LoggingView`; `WatchGym.canLog`, `crownSteps`), Log set and Skip set only move forward
  (`nextAfter`, else the list); rest covers every screen until `restEndsAt`, then "Rest over" counts
  on the set and the list until the next log; + New exercise (`NewExerciseView`, the name's rule `ExerciseName` shared with the phone) lists a made exercise from the Watch's own workouts until a snapshot holds it (`WatchGym.madeExercises`); tokens `WatchTheme.swift`; demo `HEALTH_WATCH_DEMO`.
- Recording: `ios/HealthWatch/WorkoutRun.swift` runs an HKWorkoutSession (traditional strength training, indoor; watchOS
  adds its own Smart Stack card) with its live builder from Start to Done (`GymWindow.recordingEnd`), through `WatchModel`'s
  hooks. Finish (or the phone's Done) with a logged set saves it (the import's recorded workout); none, or Delete, throws it
  away. A refused permission or failed start shows `recordingFailed`; logging goes on. The session keeps the app alive with
  the wrist down, so the rest's end taps the wrist then, the rest screen's own tap only in front (`restScreenTaps`). At launch
  a session left running is kept for an open workout, else thrown away. A workout untouched for `WatchGym.forgottenAfterMinutes`
  finishes quietly 1 s after its last change (`WatchGymForgotten.swift`; checked on a timer, after `recover()`, at the front),
  never getting a new recording; one that began after that change is thrown away (`recordingHoldsWorkout`).

## Sources: Oura

- Sleep, HRV, readiness and daily activity: Oura only (`Readiness.sleptNights`,
  `Energy.activeDays`); `sleep_segments`, `hrv_samples`, `resting_hr`, `health_daily` stay
  synced, empty and unread.
- `Readouts.health` (`HealthData/GoalReadouts.swift`), the one activity reader: `WearFill`, the
  gym correction, then the night-out shift, each kept on `DayActivity` (`deviceKcal`, `wear`,
  `gym`, `nightKcal`). `sleepNights` (`NightReadouts.swift`) feeds it and Gym's HRV; read
  through them (never `oura_daily`), wording gaps for the user's devices.
- `HealthCore/WearFill.swift`: an off half hour gets the usual (28 finished days, fully worn
  half hours outside sessions) × the share off. A finished day with no activity, or no row
  inside Oura's range, is off all day. Under 80 % worn (`Wear.tooShort`) teaches nothing.

## Readouts and speed

- Views read `Readouts` (`HealthData/Readouts.swift`) as streams. **Every readout goes through
  `observeValue(watching:)`** with a fixed region (`WatchedTables`: every table but `local_meta`,
  `oura_documents` and the Apple Health ledger, which no screen reads), re-read on a reader connection
  after a commit; never `ValueObservation.tracking(fetch)`, which made each tap wait for every readout.
- The screen reacts first: a tap shows at once, the save and re-reads follow. A pushed screen
  starts with its opener's copy (`first:`). Rare analyses (Insights) stream in (`LaterValue`). Every screen's readout runs through `ReadoutFeed.run`, which logs each stop but a cancel under a name (category "readouts"); one that stops before its first value where nothing is on screen shows "Couldn't read this from the phone's data." in grey (`ReadoutFailure`): `Observed`, Gym's `observedFeed`, `LaterValue`, a workout, Food, Night summary, Exercise history, Substances' Library, Micronutrient intake, the template editor. Screens drawn from their opener's copy and background reads only log; RootView's streams log through `ReadoutLog`. Debug only: `SIMCTL_CHILD_SPECIMEN_UNREADABLE=<name>,…` makes those readouts stop at once.
- `FastTime` parses the stored time shapes by hand; sorted indexes (`TimeIndex`, `NightTimes`,
  `SleepHistory`, `OutWindows`) replace nested scans; no mirror indexes (none measured was
  needed). `SPECIMEN_SPEED=1 swift test -c release -Xswiftc -enable-testing --filter SpeedTests`
  times a made-up year; `SpeedGolden` shows a change byte-identical.

## Views and the look

- Tokens and shared pieces (`Theme`, `CardList`,
  `WebButtonStyle`, `Chevron`, `Motion`, `NumberFields`, `AppTheme.apply()`):
  `DESIGN.md`. `TabScreen`'s title is the first section's header. A row
  that differs open and closed keeps its insets and changes its content's
  padding; stored open state is `@State` read from UserDefaults once.
- Swipes: `.swipeButtons(_, fullSwipe:, py:)` (`Views/SwipeButtons.swift`),
  never a destructive role (it removed the row itself and crashed a LIMIT
  list). The tick's sparkle: `HealthCore/Zing.swift`. Undo after a one-tap log (Substances, Body): `UndoBar`.

## Numbers, time and formatting

- Time zone Europe/Helsinki. The **food day** runs 04:00–04:00 (`FoodDay.foodDayKey`); activity
  pairs with the food day. Day-bound readouts restart when it turns (`restartingEachFoodDay`).
- Round with `jsRound`, print with `Format` (`HealthCore/JSNumber.swift`, `Format.swift`), never
  `.rounded()` or NumberFormatter: JavaScript rounds −2.5 to −2, Intl 1.005 to 1.01. Decimal
  point, space thousands, `18.10.` dates, 24 h; typed decimals via `parseDecimal` (commas work).
- `ios/Fixtures/web-logic.json` is a fixed file of the web app's answers on synthetic inputs;
  the `*FixtureTests` reproduce it, and say where Specimen departs. Real-data fixtures only in
  gitignored `ios/Fixtures/private/`.
- `Sex.pick(female:male:)` for every sex-specific number (the midpoint for intersex or
  unspecified); `Stats`, `WeightTrend`, `profileBasics`.

## Settings and the profile

- Profile: sex (female, male, intersex, unspecified, null = not set), birth date, height;
  switches `show_caffeine`, `show_nicotine`, `show_night_out`, `show_supplements`, `show_rir`
  (default false), `show_photos`, `show_blood_pressure` (default false), `alcohol_on_substances`;
  caffeine half-life and caffeine-free level, accent, Today's lists. Off only hides; logs stay.
- `HealthData/SettingsWrites.swift`: a kind per setting. Restore defaults writes each database
  default and clears `SettingsDefaults.phoneKeys` (UserDefaults: theme, sparkle, food switches, the photo reminder, the camera timer) and each database's gym frequency, hard-set muscles and Last week review switch (`HardSetMuscles`; a new demo starts without them).
- Screens (`Views/SettingsView.swift`): a list of the groups, each a row that pushes a `SettingsRoute` (`SettingsGroup.swift`, as in iOS's Settings); its screen reads `readouts.settings` itself, drawn first with the list's copy; the sheet empties its path (back at the list) when the app goes to the background.

## Today

- `HealthData/TodayReadouts.swift` → `TodayHome`; `HealthCore/Today.swift`
  (streaks from logged sessions, `hrvAverageBefore`). The morning after a
  night out: `NightEndLine` (`confirmNight`); the supplements card shows
  the list `Routine.now` picks; Monday's `WeeklyReviewCard` (`UserSession.weeklyReviewOn`); gym goal `UserSession.gymFrequency`.

## Food

- Ingredients (`foods`, per 100 g or ml) → saved meals (`meals`, `meal_items`) → `food_entries`
  + `food_entry_items` with a label snapshot. Editing an ingredient asks whether past logs change
  (`p_fix_past`, `HealthData/PastLogs.swift`); the meal editor shows the label Save keeps (`LoggedEntry.editLabel`, the rule of `writeEntryItems`). One English `name` plus optional `brand`
  (`FoodNames.swift`, "Name (Brand)").
- Micronutrients: jsonb per 100 g on `foods.micros`, snapshotted to `micros_100`, each value
  with an optional `source`; `HealthCore/Micros.swift` (catalogue), `MicroLabels.swift` (label lines), `MicroSums.swift` (merge).
- Non-meals (drinks, caffeine and supplement foods; `Nutrition.isNonMealEntry` from the item's
  `substance` snapshot, never by ABV) stay out of meal times, ✓P and suggestions.
- Meal times: `defaultMealTime` (next :00/:30, never past 03:30); `eatenAtFor` follows a night out's food day. A meal's minutes count from its food day's midnight (`foodDayMinutes(_:day:)`: 05:00 after a night out is 1740, the day's last meal) for the eating window, the last meal, usual meal times and the export; the clock-only `foodDayMinutes(_:)` is for now and Oura. Suggest a meal
  (`MealSuggest`): the evening activity estimate from 60 days of Oura half hours, then a simplex fit (`LinearProgram.swift`, 0.5–2×); answers in `meal_suggestions`. Week and Month's figures: `FoodRangeFigures` (`HealthCore/FoodRange.swift`).
- A day marked not logged (`local_day_marks`, phone-only; `HealthCore/DayMarks.swift`, `HealthData/DayMarkData.swift`): food, substances or both, a day or a from–to range up to 30 days ahead, saved in one transaction (`setDayMarks`; `clearDayMark` is Undo). A food mark removes the day's Fasted answer and Today's question; its entries stay and show, but `DayMarks.countedDays` (the readers of `summarizeDays`: week, month, Today, maintenance) makes the day not logged, and `DayMarks.counted` drops its entries for the others (streak, Micronutrient intake, protein per meal, last meal → bed, the evening estimate, next-day food, the dose analysis' kcal). Drinks and caffeine foods on it still count as substances. On screen (`Views/DayMarkSheet.swift`, rules in `HealthCore/DayMarkPick.swift`): one `.dayMarks(session)` on the tabs and inside each sheet that logs (a question can't show from under a sheet) observes `dayMarkState`, opens the sheet (from Food's and Substances' ⋯ and the Not logged rows) and asks before a log landing on a flag it counts toward (`DayMarks.asks`: a food entry counts toward food, and substances when an item has a `substance`; an intake toward substances). "Count the day again" and a tab's Undo take off only their flags (`countDayAgain`); "Keep it not logged" isn't asked again for that day while the app runs.

## Food tables, barcode and mixes

- Rules: `docs/nutrition-data.md`. `npm run food:tables` builds `ios/HealthApp/FoodTables.sqlite`
  (never edit it) from `data/food-tables/` (Fineli, Matvaretabellen, USDA, the crosswalk, the
  Open Food Facts list) and `data/food-profiles/`.
- `FoodTables.fill` keeps values without a table source, then adds picks
  in table order (a zero blocks lower tables); `rank` across all three
  tables, the form's macros first. `FoodProfiles`: prefer lines and study
  estimates, review lines read back through the paste box (`PasteReview`).
- `FoodMix.solve`: grams per 100 g from the label (bounded least
  squares); typed weights kept; a nutrient only when ≥ 90 % of the weight
  has it. `foods.recipe` stores the parts.
- Barcode: `Views/BarcodeScanner.swift`, `OpenFoodFactsFetch` (one GET,
  `OFF_CONTACT` in the User-Agent), `OpenFoodFacts*.swift` (label lines,
  energy check, UPC-E), `BarcodeFill` (take a fill back);
  `foods.barcode`, `catalog_source`.

## Calorie goal and activity

- `HealthCore/{Energy,EnergyGoal,EnergyLearning}.swift`: goal = resting + digestion + learned
  correction + the food day's activity − `deficit_kcal` (−1000…1000,
  negative = surplus; a typed value outside is refused, `clampDeficit`
  only for presets). `dayGoal`, `goalRows` (`Maintenance.learnedRow` with its digestion,
  as Insights); `GoalSnapshot` saved to `daily_goals` by `keep` when Food or Today is viewed.
- Maintenance: a Kalman correction learned from every Sunday window in
  180 days, digestion from what was eaten
  (`estimateMaintenance(learnDays:digestionFromEaten:)`); a 0-activity or
  `tooShort` day is no data. Mifflin–St Jeor fallback.
- Gym calories (`ActivityMinutes.swift`): `GymWindow` takes a session from the log (Start if
  0–15 min before the first ✓, else the first ✓, to the last ✓; none from a later food day),
  matched to a flat stretch up to the later of Done and the last ✓, from Start when the Watch recorded it
  (`gymSessions`: a `local_watch_workouts` row, and `GymSets` by each exercise's primary muscle through `Muscles.of`);
  `gymCorrection` adds `sessionKcal` (kg × per-set kcal, at most 6 MET, 3.5 MET with no sets; the day's trend kg, else the first weigh-in's) over a stretch half inside. Recent sessions: `sessionEnergy`; Goal's Activity: `activityParts`.

## Gym

- Tables: `workout_templates` (`archived`), `template_exercises`, `exercises`,
  `workout_sessions` (`template_id`, `exercise_ids`, `started_at`, `finished_at`), `sets`
  (`done_at`, RIR 0–5); `saveSessionSets` replaces a workout's sets in one transaction, a set out of range (`SessionSets.refusal`) kept as stored, or left out when new, while the rest saves (`HealthData/SessionSetWrites.swift`).
- **The freeze:** `freeze_session_exercises` writes each following workout's `exercise_ids`
  before a template changes, so deleting a template or exercise keeps every workout's list and
  sets (`supabase/tests/train-templates.test.ts`); Specimen does it locally and holds those
  workouts. `delete_exercise_if_unused` refuses one with sets.
- Specimen: `TrainReadouts.swift`, read in `TrainHomeReadouts.swift` (`TrainHome`: `chosen`, `lastUsedId` skipping archived,
  `hardSets`, `yourExercises`), `TrainWrites`, `TemplateWrites` (`setTemplateOrder`: an UPDATE per
  moved row, one transaction), `ExerciseWrites`; the list is `HealthCore/ExerciseCatalog.swift`. A workout
  started on the Watch is an ordinary one here ("Apple Health and the Watch").
- `Strength` (e1RM from sets with reps + RIR ≤ 12, `E1rmRule.web` the fixture's reps ≤ 12; no RIR
  counts as `assumedRir` 2; warm-ups add nothing), `Muscles` (13, Abs last; primary 1 set, secondary 1/¾/½/¼: own `secondary_shares`, else the list's by
  name, else ½; food-day hard sets: Week 7, Month 30 × 7/30; band 10–20; all counted, screens leave out `hardSetsOff`), `Deload`, `Readiness`
  (ln HRV), `SessionSets` (`isLive`: an earlier day's workout writes no ✓ or Done time;
  `isFinished`: Done keeps an end set by Done, Finish or by hand, later than the last ✓); volume × `Equipment.loadFactor`. A workout with no sets goes once it is a day old (`TrainView`'s task).

## Body, blood pressure and photos

- `WeightTrend`; `WeighIn` (a past day's weigh-in at the first free
  minute from 10:00Z; `tap` picks what Log weight does, its Undo `UndoBar`).
  `blood_pressure_readings` (range checks, systolic above diastolic);
  `BloodPressure.swift` refuses, never rounds; a form's date (`NowDatePicker`) follows the clock until picked.
- Photos: `HealthCore/Photos.swift` (schedule, reminder days),
  `PhotoEncoding` (upright, 3:4, 1600 and 360 px, no EXIF or GPS),
  `PhotoFiles` (the phone's copies; older originals downloaded once
  through signed URLs). `savePhoto` stores both files, then the row; a
  refused row removes the files. Photos are never sent.
  `ios/HealthApp/PhotoReminder.swift`.

## Substances and nights out

- With calories it's a food: drinks (`foods.substance = 'alcohol'`, `abv`) and caffeine foods
  log as food entries with an exact time; calorie-free caffeine, nicotine and supplements go to
  `intake_products` and `intake_entries` (`HealthCore/Substances.swift`).
- A night out's state is never stored: `NightsOut.resolve` works it out from `nights`, logs and
  sleeps. It ends at sleep onset (even after End), else End, else 3 h after the last log; while
  on, logs go to its food day and Oura's active kcal after 04:00 moves to it.
- **Specimen settles nights out** after each save and pull (`UserSession.afterSave` →
  `LocalDatabase.settleRecentNights`, `HealthData/NightSettling.swift`), in one local transaction:
  nights started in the last 48 h whose resolved end differs from the stored one get `settleNight`
  (re-days food entries as the server's `settle_night` did). After a run stored = resolved, so a
  second run settles nothing. End = `endNight` + `settleNight`. Deleting a night keeps its logs; food after 04:00 goes back to the next day.
- Layout, Edit mode: `SubstancesLayout.swift`. Caffeine left, clear time: the half-life in use (`HalfLifeSource`).

## Supplements

- `substance = 'supplement'` on intake products and foods. AM/PM or Daily
  and As needed lists (`intake_routine_items`, `set_routine_items` sets a
  list whole), schedules, skips (named after the item goes); a tick logs
  with `routine`. `Routine.swift`: removing never deletes. A strength is a
  micronutrient only for a nutrient's name (`nutrientForName`); a pasted label counts in its place (Several ingredients, `SupplementContents`).
- Switches by name (`SupplementSwitches`, `setSupplementSwitches`): Affects sleep's hours
  (`affects_sleep_hours`; a nicotine product's own too), `half_life_hours`, `sleep_effect`
  (null = negative, 'positive' = a sleep aid); `in_insights` off leaves Substances and sleep.

## Night summary

- `HealthCore/NightSummary.swift`: a unit per sleep, keyed by the evening's
  food day; its logs from the previous sleep onset (≤ 24 h) or the night
  out. Est. BAC (`Bac.swift`: r by Forrest's BMI with your height, else Widmark's
  0.68/0.55; 0.15 ‰/h), never live; `AlcoholSleep.swift`: its exact area over onset →
  min(waking, +6 h) at 0.10/0.15/0.20 ‰/h, hours ≥ 0.05 ‰, the first trend weight before a weigh-in (`Bac.trendWeight`).
- Late (`LateDoses.swift`, read by `ExposureReadouts.swift`): ≥ 10 g alcohol in 12 h, nicotine in
  its product's hours (6), caffeine's night level left or a big dose (`CaffeineBigDose`, same-time doses summed; a
  caffeine night on the phone too), an item by its hours or half-life (5 back). Late nights leave the normals
  unless each substance is late on over 1 in 4: of the HRV lists (`Marks.withoutMarked`), else of the 60 nights before (`NightMark.pattern`). Today's line:
  `NightReasons`; the screen lists a supplement only with Affects sleep on (`NightScreen.items`, `NightReasons.listed`; `NightInputs.items` keeps all). `NightOutcomes`: 60 nights in 120 days (same device, ≥ 7), HRV recovery, next day.
- Unknown nights (`UnknownNights.apply` in `marked`, so every reader): the night keyed by an evening marked not logged for substances has no mark (`substancesNotLogged`), is never `inNormal` and is in neither number of the 1 in 4 counts; no low-HRV flag. It shows on Today's card and in Recent nights only with a night out (`NightReasons.shows`), then with "Substances weren't logged this day."; Today asks for it after "Not logged" (`SubstancesTooQuestion`).

## Insights

- `HealthData/InsightsReadouts.swift`, `NutrientReadouts.swift`, `DoseReadouts.swift`; closed rows: Last week review, Food,
  Gym, Sleep, How the app works, each a heading over one card (`InsightHeading`), all drawn before `insightsHome` comes (`observedFeed`; values follow); Substances and sleep, over a page opened, its own screen (`InsightLink`).
- Substances and sleep (`DoseResponse.swift`, `DoseFits.swift`, `SupplementResponse.swift`,
  `Regression.swift`): nights vs their own normal (HRV in log points); matched
  nights (bedtime ±120 min) until 5 exposed and 5 clean (`Dose.fitNights`),
  then a Bayesian fit (`bayesLinear`, `fitEffect`) with caffeine left and
  bedtime, for Alcohol the load too once every night has one (`AlcoholSleep`).
  Supplements by name, others left out (`isLeftOut`); the half-life fit kept. Unknown nights are split
  off first (`UnknownNights.split`, `DoseData.unknownNights`), so Last meal → bed leaves them too. The card counts them in its period (`UnknownNights.count`).
- Last meal → bed (`MealTiming.swift`, split at 180 min), Micronutrient intake (`NutrientGaps`,
  clear gaps under 0.8 or over an upper level; `.summary` folds the met rows), sleep regularity
  in minutes (from sleep onset, `Night.onset` else bedtime start; late nights 3 h off), Training volume, What this app fixes (`AppFixesView`, static text).

## Export and How the app works

- Food export (`HealthCore/Export*.swift`, `ExportReadouts.swift`): JSON and CSV in the web's
  key order, with night inputs; `day_marks` and a food-marked day's `food_not_logged` (out of `days_logged`, the averages and the CSV) only when the range has marks. Raw data (`RawExport.swift`): each table, `SELECT *`, unrounded, `local_day_marks` included.
- `Views/HowText.swift`, by hand: a short topic per input (≤ 5 bullets, ≤ 160 words,
  `how-text.test.ts`; numbers it states equal their constants, `how-numbers.test.ts`); full
  text in `docs/how-the-app-works.md`, both kept current. Sources (`Views/SourcesView.swift`):
  `HealthCore/ScienceSources.swift`, values from the constants, = the doc's "Sources"
  (`ScienceSourcesTests`); every study the app's text names is listed (`how-basis.test.ts`).

## Tests

- `swift test` (the stop gate's when `ios/` changes): hidden problems only;
  opt-in `LiveServerTests` (signed out, Oura's and the history tables
  answer and show nothing); `PhoneWritesTests` (every save's rows).
- `npm run test:rls`: users A and B on local Supabase; B reaches none of
  A's rows or files (`supabase/tests/rls/`); fails on RLS off or no fixture.
- The push gate before a push to main: `npm test`, `deno check`, RLS when migrations change;
  `swift test` and the Simulator build only when `ios/` or a file the Swift tests read differs from `origin/main`.
