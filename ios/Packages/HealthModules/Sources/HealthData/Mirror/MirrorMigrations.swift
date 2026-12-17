// The phone's data tables as GRDB migrations. The phone keeps the saves
// (local-first step 3), so a table is never rebuilt empty: a change to one
// is a new migration here (`ALTER TABLE … ADD COLUMN …`, a new CREATE TABLE;
// a new check or key: a rebuild as PhoneRulesMigration does) together with
// its line in the hand-kept `MirrorSchema`, and `MirrorMigrationTests` fails
// until the two match.
//
// Frozen: never edit a registered migration; add a new one.
import GRDB

enum MirrorMigrations {
  /// Registers the mirror's migrations after the local tables' first one.
  static func register(in m: inout DatabaseMigrator) {
    m.registerMigration("1c mirror tables v1") { db in
      try adoptOrCreate(db, sql: v1)
    }
    // 20261110204656_profile_feature_switches.sql: Show RIR, Supplements and
    // Progress photos. No full download: the server's rows have its default
    // (true, the same as here) until the phone changes one, since nothing
    // else writes these columns.
    m.registerMigration("mirror: profile.show_rir, show_supplements, show_photos") { db in
      try db.execute(sql: "ALTER TABLE profile ADD COLUMN show_rir INTEGER NOT NULL DEFAULT 1")
      try db.execute(sql: "ALTER TABLE profile ADD COLUMN show_supplements INTEGER NOT NULL DEFAULT 1")
      try db.execute(sql: "ALTER TABLE profile ADD COLUMN show_photos INTEGER NOT NULL DEFAULT 1")
    }
    // 20261111004621_skips_outlive_their_item.sql: a skip keeps its item's
    // name when the item is purged. Null on every existing row, here and on
    // the server, so no full download.
    m.registerMigration("mirror: intake_routine_skips.name") { db in
      try db.execute(sql: "ALTER TABLE intake_routine_skips ADD COLUMN name TEXT")
    }
    // 20261111072656_blood_pressure_readings.sql: the new synced table and
    // Show Blood pressure (off). The table is new on the server too and the
    // switch has its default there, so no full download.
    m.registerMigration("mirror: blood_pressure_readings, profile.show_blood_pressure") { db in
      try db.execute(
        sql: #"CREATE TABLE "blood_pressure_readings" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "measured_at" TEXT NOT NULL, "systolic" INTEGER NOT NULL, "diastolic" INTEGER NOT NULL, "pulse" INTEGER, "note" TEXT, "source" TEXT NOT NULL, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#
      )
      try db.execute(sql: "ALTER TABLE profile ADD COLUMN show_blood_pressure INTEGER NOT NULL DEFAULT 0")
    }
    // 20261111075856_caffeine_free_level.sql: the caffeine-free night level
    // (normal). The server's rows have the same default, so no full download.
    m.registerMigration("mirror: profile.caffeine_free_level") { db in
      try db.execute(sql: "ALTER TABLE profile ADD COLUMN caffeine_free_level TEXT NOT NULL DEFAULT 'normal'")
    }
    // 20261111091541_caffeine_half_life_choice.sql: which caffeine half-life
    // Specimen uses (nights) and your own number (none). The server's rows have
    // the same defaults, so no full download.
    m.registerMigration("mirror: profile.caffeine_half_life_source, caffeine_half_life_own_h") { db in
      try db.execute(sql: "ALTER TABLE profile ADD COLUMN caffeine_half_life_source TEXT NOT NULL DEFAULT 'nights'")
      try db.execute(sql: "ALTER TABLE profile ADD COLUMN caffeine_half_life_own_h REAL")
    }
    // 20261112182032_template_archived.sql: Archive template. Every
    // server row has its default (false, the same as here), so no full
    // download.
    m.registerMigration("mirror: workout_templates.archived") { db in
      try db.execute(sql: "ALTER TABLE workout_templates ADD COLUMN archived INTEGER NOT NULL DEFAULT 0")
    }
    // 20261113144157_food_recipe.sql: a mixed food's recipe (Food plan step
    // 2c). Every server row has null (the same as here), so no full download.
    m.registerMigration("mirror: foods.recipe") { db in
      try db.execute(sql: "ALTER TABLE foods ADD COLUMN recipe TEXT")
    }
    // 20261113161352_food_barcode.sql: a food's barcode and where it was made
    // from (Food plan step 3). Every server row has null, so no full
    // download. The index is the phone's own: a scan finds the food offline.
    m.registerMigration("mirror: foods.barcode, catalog_source") { db in
      try db.execute(sql: "ALTER TABLE foods ADD COLUMN barcode TEXT")
      try db.execute(sql: "ALTER TABLE foods ADD COLUMN catalog_source TEXT")
      try db.execute(sql: "CREATE INDEX foods_barcode ON foods (barcode)")
    }
    // 20261116100330_food_names_brand.sql: a food's English name and brand,
    // snapshotted in logs like the name. Every server row has null, so no
    // full download; the translated names arrive as ordinary changes.
    m.registerMigration("mirror: foods/food_entry_items.name_en, brand") { db in
      for table in ["foods", "food_entry_items"] {
        try db.execute(sql: "ALTER TABLE \(table) ADD COLUMN name_en TEXT")
        try db.execute(sql: "ALTER TABLE \(table) ADD COLUMN brand TEXT")
      }
    }
    // 20261116144731_food_names_english_only.sql: one name, in English. The
    // server moved a saved English name into `name`; the same here, so the
    // phone shows it at once, before those rows arrive again as changes.
    m.registerMigration("mirror: foods/food_entry_items name_en into name") { db in
      for table in ["foods", "food_entry_items"] {
        try db.execute(sql: """
          UPDATE \(table) SET name = trim(name_en)
           WHERE nullif(trim(name_en), '') IS NOT NULL AND name <> trim(name_en)
          """)
        try db.execute(sql: "ALTER TABLE \(table) DROP COLUMN name_en")
      }
    }
    // 20261118183101_oura_wear_time.sql: Oura's non-wear seconds and
    // 5-minute classes. The server filled them with an UPDATE, which stamps
    // a new change_xid, so those rows arrive as ordinary changes (no full
    // download); rows it didn't touch stay null, as here.
    m.registerMigration("mirror: oura_daily.non_wear_s, class_5_min") { db in
      try db.execute(sql: "ALTER TABLE oura_daily ADD COLUMN non_wear_s INTEGER")
      try db.execute(sql: "ALTER TABLE oura_daily ADD COLUMN class_5_min TEXT")
    }
    // 20261118203535_watch_readings.sql: the Watch's VO2 max, breathing rate
    // and wrist temperature (Apple Health step 3). New and empty on the
    // server too, so no full download.
    m.registerMigration("mirror: watch_readings") { db in
      try db.execute(
        sql: #"CREATE TABLE "watch_readings" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "kind" TEXT NOT NULL, "measured_at" TEXT NOT NULL, "ended_at" TEXT, "value" REAL NOT NULL, "device" TEXT, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#
      )
    }
    // 20261121150738_supplement_switches.sql: a supplement's Affects sleep
    // and recovery hours (null = off) and Show in Insights (true). Every
    // server row has those defaults, so no full download.
    m.registerMigration("mirror: intake_products/foods.affects_sleep_hours, in_insights") { db in
      for table in ["intake_products", "foods"] {
        try db.execute(sql: "ALTER TABLE \(table) ADD COLUMN affects_sleep_hours REAL")
        try db.execute(sql: "ALTER TABLE \(table) ADD COLUMN in_insights INTEGER NOT NULL DEFAULT 1")
      }
    }
    // 20261124113448_exercise_secondary_shares.sql: a muscle's share of a set
    // when changed in the app (null = the defaults). Every server row has
    // null, so no full download. Its check runs in `TrainChecks.shares`
    // before a write, not as a rebuilt table rule.
    m.registerMigration("mirror: exercises.secondary_shares") { db in
      try db.execute(sql: "ALTER TABLE exercises ADD COLUMN secondary_shares TEXT")
    }
    // 20261125141559_late_dose_settings.sql: a supplement's half-life (null =
    // none) and effect on sleep (null = negative, or 'positive'). Every
    // server row has null, so no full download. Their checks run in
    // `LoggedInput` before a write, not as a rebuilt table rule.
    m.registerMigration("mirror: intake_products/foods.half_life_hours, sleep_effect") { db in
      for table in ["intake_products", "foods"] {
        try db.execute(sql: "ALTER TABLE \(table) ADD COLUMN half_life_hours REAL")
        try db.execute(sql: "ALTER TABLE \(table) ADD COLUMN sleep_effect TEXT")
      }
    }
  }

  /// The phone's tables changed after step 3 (LocalDatabase.migrator
  /// registers these last). The next one: a new migration at the end, e.g.
  ///   m.registerMigration("phone: foods.x") { db in
  ///     try db.execute(sql: "ALTER TABLE foods ADD COLUMN x TEXT")
  ///   }
  static func registerAfterStep3(in m: inout DatabaseMigrator) {
    // Local-first step 5: every Oura record as Oura sent it, fetched by the
    // phone and, once, the server's archive.
    m.registerMigration("phone: oura_documents") { db in
      try db.execute(
        sql: #"CREATE TABLE "oura_documents" ("user_id" TEXT NOT NULL, "kind" TEXT NOT NULL, "oura_id" TEXT NOT NULL, "day" TEXT, "start_at" TEXT, "end_at" TEXT, "data" TEXT NOT NULL, "synced_at" TEXT NOT NULL, PRIMARY KEY ("kind", "oura_id"))"#
      )
      try db.execute(sql: #"CREATE INDEX "oura_documents_kind_day" ON "oura_documents" ("kind", "day")"#)
    }
    // Audit cleanup step 6: the label history's triggers, made at step 3
    // before the late-dose settings, save a version's half-life and effect
    // on sleep too, as the server's (to_jsonb of the old row) does. When a
    // version is saved stays as it was.
    m.registerMigration("phone: label history keeps half_life_hours, sleep_effect") { db in
      for name in ["foods_history", "intake_products_history"] {
        // The end of json_object(…) and of VALUES (…).
        let tail = ")); END"
        guard let old = MirrorRules.triggers.first(where: { $0.hasPrefix("CREATE TRIGGER \(name) ") }), old.hasSuffix(tail) else {
          throw LocalDatabase.ChangeFailed(reason: "The \(name) trigger isn't as step 3 made it.")
        }
        try db.execute(sql: "DROP TRIGGER \(name)")
        let keys = #", 'half_life_hours', OLD."half_life_hours", 'sleep_effect', OLD."sleep_effect""#
        try db.execute(sql: String(old.dropLast(tail.count)) + keys + tail)
      }
    }
    // Audit cleanup step 6 (your 5a): label versions downloaded from the
    // server kept the server's user id; they take the phone's owner id, as
    // every other row (`ServerDownloads.keepHistory` now does so).
    m.registerMigration("phone: label history rows under the owner id") { db in
      for name in ["foods_history", "intake_products_history"] {
        try db.execute(
          sql: """
            UPDATE \(name) SET user_id = (SELECT value FROM local_meta WHERE key = 'owner')
            WHERE EXISTS (SELECT 1 FROM local_meta WHERE key = 'owner')
            """)
      }
    }
  }

  /// A phone that ran 1a/1b already has the mirror tables, made by the old
  /// rebuild-on-change code, which stored their CREATE statements in
  /// local_meta 'mirror_schema'. Same statements: kept with their data and
  /// watermark. Anything else: rebuilt empty (no unsent writes existed
  /// before 1c) and downloaded again.
  static func adoptOrCreate(_ db: Database, sql: [String]) throws {
    let had = try String.fetchOne(db, sql: "SELECT value FROM local_meta WHERE key = 'mirror_schema'")
    try db.execute(sql: "DELETE FROM local_meta WHERE key = 'mirror_schema'")
    if had == sql.joined(separator: ";\n") { return }
    let existing = try String.fetchAll(
      db,
      sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'local\\_%' ESCAPE '\\' AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\' AND name <> 'grdb_migrations'")
    for name in existing { try db.drop(table: name) }
    for statement in sql { try db.execute(sql: statement) }
    try db.execute(sql: "DELETE FROM local_downloads")
    try needsFullDownload(db)
  }

  /// Clears the old sync's download marks (kept for the migrations that
  /// call it; nothing reads these keys since step 5).
  static func needsFullDownload(_ db: Database) throws {
    try db.execute(sql: "DELETE FROM local_meta WHERE key IN ('downloaded_at', 'watermark', 'synced_at')")
  }

  /// The 34 tables as the server had them at step 1b (migration
  /// 20261108160000_sync_tracking.sql).
  static let v1: [String] = [
    #"CREATE TABLE "body_weights" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "measured_at" TEXT NOT NULL, "kg" REAL NOT NULL, "source" TEXT NOT NULL, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "daily_goals" ("user_id" TEXT NOT NULL, "day" TEXT NOT NULL, "kind" TEXT NOT NULL, "total_kcal" INTEGER NOT NULL, "baseline_kcal" INTEGER NOT NULL, "resting_kcal" INTEGER, "resting_from" TEXT, "digestion_kcal" INTEGER, "adjustment_kcal" INTEGER, "activity_kcal" INTEGER NOT NULL, "activity_source" TEXT, "deficit_kcal" INTEGER NOT NULL, "protein_g" INTEGER, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("user_id", "day"))"#,
    #"CREATE TABLE "exercises" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "name" TEXT NOT NULL, "muscle_group" TEXT NOT NULL, "equipment" TEXT NOT NULL, "is_dumbbell" INTEGER NOT NULL, "increment_kg" REAL NOT NULL, "created_at" TEXT NOT NULL, "rest_seconds" INTEGER NOT NULL, "note" TEXT, "secondary_muscles" TEXT, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "food_day_marks" ("user_id" TEXT NOT NULL, "day" TEXT NOT NULL, "status" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("user_id", "day"))"#,
    #"CREATE TABLE "food_entries" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "day" TEXT NOT NULL, "name" TEXT NOT NULL, "meal_id" TEXT, "eaten_at" TEXT, "created_at" TEXT NOT NULL, "routine" TEXT, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "food_entry_items" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "entry_id" TEXT NOT NULL, "food_id" TEXT, "position" INTEGER NOT NULL, "name" TEXT NOT NULL, "grams" REAL NOT NULL, "kcal_100g" REAL NOT NULL, "protein_100g" REAL NOT NULL, "carbs_100g" REAL NOT NULL, "fat_100g" REAL NOT NULL, "fiber_100g" REAL, "unit" TEXT NOT NULL, "micros_100" TEXT NOT NULL, "abv" REAL, "substance" TEXT, "serving" REAL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "foods" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "name" TEXT NOT NULL, "kcal_100g" REAL NOT NULL, "protein_100g" REAL NOT NULL, "carbs_100g" REAL NOT NULL, "fat_100g" REAL NOT NULL, "fiber_100g" REAL, "default_grams" REAL, "archived" INTEGER NOT NULL, "created_at" TEXT NOT NULL, "unit" TEXT NOT NULL, "micros" TEXT NOT NULL, "substance" TEXT, "abv" REAL, "serving" REAL, "kcal_auto" INTEGER NOT NULL, "deleted_at" TEXT, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "health_daily" ("user_id" TEXT NOT NULL, "source" TEXT NOT NULL, "day" TEXT NOT NULL, "steps" INTEGER, "active_kcal" INTEGER, "basal_kcal" INTEGER, "synced_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("user_id", "source", "day"))"#,
    #"CREATE TABLE "hrv_samples" ("user_id" TEXT NOT NULL, "source" TEXT NOT NULL, "measured_at" TEXT NOT NULL, "ms" REAL NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("user_id", "source", "measured_at"))"#,
    #"CREATE TABLE "intake_entries" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "substance" TEXT NOT NULL, "product_id" TEXT, "name" TEXT NOT NULL, "unit" TEXT NOT NULL, "dose" REAL NOT NULL, "content" TEXT NOT NULL, "strength" REAL, "strength_unit" TEXT, "taken_at" TEXT NOT NULL, "created_at" TEXT NOT NULL, "routine" TEXT, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "intake_products" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "substance" TEXT NOT NULL, "name" TEXT NOT NULL, "unit" TEXT NOT NULL, "default_dose" REAL NOT NULL, "content" TEXT NOT NULL, "strength" REAL, "strength_unit" TEXT, "archived" INTEGER NOT NULL, "position" INTEGER NOT NULL, "created_at" TEXT NOT NULL, "deleted_at" TEXT, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "intake_routine_items" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "routine" TEXT NOT NULL, "product_id" TEXT, "food_id" TEXT, "position" INTEGER NOT NULL, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "intake_routine_schedules" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "product_id" TEXT, "food_id" TEXT, "every_days" REAL NOT NULL, "start_day" TEXT NOT NULL, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "intake_routine_skips" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "routine" TEXT NOT NULL, "product_id" TEXT, "food_id" TEXT, "day" TEXT NOT NULL, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "meal_items" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "meal_id" TEXT NOT NULL, "food_id" TEXT NOT NULL, "position" INTEGER NOT NULL, "grams" REAL NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "meal_suggestions" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "created_at" TEXT NOT NULL, "day" TEXT NOT NULL, "status" TEXT NOT NULL, "meal_id" TEXT, "entry_id" TEXT, "name" TEXT NOT NULL, "items" TEXT NOT NULL, "kcal" REAL NOT NULL, "protein_g" REAL NOT NULL, "kcal_left" REAL, "protein_left_g" REAL, "activity_through" TEXT, "active_so_far" INTEGER, "bedtime_min" INTEGER, "expected_raw" INTEGER, "correction" INTEGER, "goal_by_bedtime" INTEGER, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "meals" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "name" TEXT NOT NULL, "archived" INTEGER NOT NULL, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "nights" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "day" TEXT NOT NULL, "started_at" TEXT NOT NULL, "ended_at" TEXT, "resumed_at" TEXT, "end_at" TEXT, "end_source" TEXT, "confirmed_at" TEXT, "no_sleep" INTEGER NOT NULL, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "nutrition_targets" ("user_id" TEXT NOT NULL, "daily_kcal" INTEGER, "weekly_kcal" INTEGER, "daily_protein_g" INTEGER, "updated_at" TEXT NOT NULL, "deficit_kcal" INTEGER NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("user_id"))"#,
    #"CREATE TABLE "nutrition_targets_history" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "changed_at" TEXT NOT NULL, "data" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "oura_connection" ("user_id" TEXT NOT NULL, "connected_at" TEXT NOT NULL, "last_sync_at" TEXT, "last_error" TEXT, "sync_started_at" TEXT, "activity_backfill_at" TEXT, "history_from" TEXT, "history_done_at" TEXT, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("user_id"))"#,
    #"CREATE TABLE "oura_daily" ("user_id" TEXT NOT NULL, "day" TEXT NOT NULL, "sleep_score" INTEGER, "readiness_score" INTEGER, "activity_score" INTEGER, "steps" INTEGER, "active_kcal" INTEGER, "hrv_avg" INTEGER, "lowest_hr" INTEGER, "avg_hr" REAL, "total_sleep_s" INTEGER, "deep_s" INTEGER, "rem_s" INTEGER, "light_s" INTEGER, "time_in_bed_s" INTEGER, "efficiency" INTEGER, "latency_s" INTEGER, "bedtime_start" TEXT, "bedtime_end" TEXT, "temp_deviation" REAL, "raw" TEXT NOT NULL, "synced_at" TEXT NOT NULL, "total_kcal" INTEGER, "activity_halfhours" TEXT, "activity_through" TEXT, "flat_stretches" TEXT, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("user_id", "day"))"#,
    #"CREATE TABLE "photo_settings" ("user_id" TEXT NOT NULL, "poses" TEXT NOT NULL, "reminder_weekday" INTEGER NOT NULL, "reminder_time" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "photo_day_from" TEXT, "photo_day_to" TEXT, "frequency" TEXT NOT NULL, "second_weekday" INTEGER NOT NULL, "cycle_start" TEXT, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("user_id"))"#,
    #"CREATE TABLE "profile" ("user_id" TEXT NOT NULL, "sex" TEXT, "birth_date" TEXT, "height_cm" REAL, "show_micros_missing" INTEGER NOT NULL, "updated_at" TEXT NOT NULL, "caffeine_half_life_h" REAL, "caffeine_half_life_at" TEXT, "rest_after_last_set" INTEGER NOT NULL, "today_am" INTEGER NOT NULL, "today_am_until" INTEGER NOT NULL, "today_pm" INTEGER NOT NULL, "today_pm_from" INTEGER NOT NULL, "show_caffeine" INTEGER NOT NULL, "show_nicotine" INTEGER NOT NULL, "show_night_out" INTEGER NOT NULL, "supplement_daily" INTEGER NOT NULL, "accent_color" TEXT, "alcohol_on_substances" INTEGER NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("user_id"))"#,
    #"CREATE TABLE "profile_history" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "changed_at" TEXT NOT NULL, "data" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "progress_photos" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "taken_at" TEXT NOT NULL, "day" TEXT NOT NULL, "pose" TEXT NOT NULL, "path" TEXT NOT NULL, "thumb_path" TEXT NOT NULL, "width" INTEGER NOT NULL, "height" INTEGER NOT NULL, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "resting_hr" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "measured_at" TEXT NOT NULL, "bpm" INTEGER NOT NULL, "source" TEXT NOT NULL, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "runs" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "started_at" TEXT NOT NULL, "distance_m" INTEGER NOT NULL, "duration_s" INTEGER NOT NULL, "avg_hr" INTEGER, "source" TEXT NOT NULL, "created_at" TEXT NOT NULL, "active_kcal" INTEGER, "max_hr" INTEGER, "ended_at" TEXT, "oura_id" TEXT, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "sets" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "session_id" TEXT NOT NULL, "exercise_id" TEXT NOT NULL, "position" INTEGER NOT NULL, "reps" INTEGER NOT NULL, "weight_kg" REAL NOT NULL, "is_warmup" INTEGER NOT NULL, "rir" INTEGER, "created_at" TEXT NOT NULL, "done_at" TEXT, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "sleep_segments" ("user_id" TEXT NOT NULL, "source" TEXT NOT NULL, "start_at" TEXT NOT NULL, "end_at" TEXT NOT NULL, "stage" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("user_id", "source", "start_at", "stage"))"#,
    #"CREATE TABLE "template_exercises" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "template_id" TEXT NOT NULL, "exercise_id" TEXT NOT NULL, "position" INTEGER NOT NULL, "target_sets" INTEGER NOT NULL, "rep_low" INTEGER NOT NULL, "rep_high" INTEGER NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "workout_sessions" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "template_id" TEXT, "performed_at" TEXT NOT NULL, "notes" TEXT, "created_at" TEXT NOT NULL, "started_at" TEXT, "finished_at" TEXT, "plan" TEXT, "exercise_ids" TEXT, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "workout_templates" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "name" TEXT NOT NULL, "created_at" TEXT NOT NULL, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "workouts" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "source" TEXT NOT NULL, "kind" TEXT NOT NULL, "activity" TEXT NOT NULL, "started_at" TEXT NOT NULL, "ended_at" TEXT, "duration_s" INTEGER NOT NULL, "distance_m" INTEGER, "active_kcal" INTEGER, "avg_hr" INTEGER, "max_hr" INTEGER, "intensity" TEXT, "created_at" TEXT NOT NULL, "oura_id" TEXT, "updated_at" TEXT NOT NULL, "change_xid" INTEGER NOT NULL, PRIMARY KEY ("id"))"#,
  ]
}
