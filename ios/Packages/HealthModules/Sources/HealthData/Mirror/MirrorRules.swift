// Made once by scripts/phone-rules.mts on 2026-11-22 from the server's final
// schema (local-first plan step 3): 103 checks (12 translated by hand), 18 foreign keys,
// 12 unique keys, the label history tables and the five triggers. Part of a
// registered migration: never edited, never made again.

enum MirrorRules {
  struct Rules: Sendable {
    let table: String
    let checks: [String]
    let foreignKeys: [String]
    let unique: [String]
  }

  static let tables: [Rules] = [
    Rules(
      table: "blood_pressure_readings",
      checks: [
        #"((diastolic >= 30) AND (diastolic <= 200))"#,
        #"((note IS NULL) OR ((length(note) >= 1) AND (length(note) <= 200)))"#,
        #"((pulse >= 20) AND (pulse <= 250))"#,
        #"(source IN ('manual', 'apple_health'))"#,
        #"((systolic >= 50) AND (systolic <= 300))"#,
        #"(systolic > diastolic)"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "body_weights",
      checks: [
        #"((kg > 0) AND (kg < 500))"#,
        #"(source IN ('manual', 'apple_health'))"#,
      ],
      foreignKeys: [],
      unique: [
        #"CREATE UNIQUE INDEX "body_weights_source_time_key" ON "body_weights" ("user_id", "source", "measured_at")"#,
      ]
    ),
    Rules(
      table: "daily_goals",
      checks: [
        #"(kind IN ('maintenance', 'fixed'))"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "exercises",
      checks: [
        #"((note IS NULL) OR (length(note) <= 200))"#,
        #"((rest_seconds >= 15) AND (rest_seconds <= 600))"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "food_day_marks",
      checks: [
        #"(status IN ('fasted', 'not_logged'))"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "food_entries",
      checks: [
        #"(routine IN ('am', 'pm', 'daily'))"#,
      ],
      foreignKeys: [
        #"FOREIGN KEY ("meal_id") REFERENCES "meals" ("id") ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED"#,
      ],
      unique: []
    ),
    Rules(
      table: "food_entry_items",
      checks: [
        #"(grams > 0)"#,
        #"(serving > 0)"#,
        #"(unit IN ('g', 'ml'))"#,
      ],
      foreignKeys: [
        #"FOREIGN KEY ("entry_id") REFERENCES "food_entries" ("id") ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED"#,
        #"FOREIGN KEY ("food_id") REFERENCES "foods" ("id") ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED"#,
      ],
      unique: []
    ),
    Rules(
      table: "foods",
      checks: [
        #"((abv >= 0) AND (abv <= 100))"#,
        #"((abv IS NULL) OR (unit = 'ml'))"#,
        #"((affects_sleep_hours IS NULL) OR ((affects_sleep_hours > 0) AND (affects_sleep_hours <= 24)))"#,
        #"substance IS NOT 'alcohol' OR abv IS NOT NULL"#,
        #"barcode IS NULL OR (length(barcode) BETWEEN 8 AND 14 AND barcode NOT GLOB '*[^0-9]*')"#,
        #"((brand IS NULL) OR ((length(brand) >= 1) AND (length(brand) <= 80)))"#,
        #"(carbs_100g >= 0)"#,
        #"((catalog_source IS NULL) OR (catalog_source = 'openfoodfacts'))"#,
        #"(default_grams > 0)"#,
        #"(fat_100g >= 0)"#,
        #"(fiber_100g >= 0)"#,
        #"(kcal_100g >= 0)"#,
        #"(protein_100g >= 0)"#,
        #"recipe IS NULL OR (json_type(recipe) = 'array' AND json_array_length(recipe) <= 100)"#,
        #"(serving > 0)"#,
        #"(substance IN ('alcohol', 'caffeine', 'supplement'))"#,
        #"(unit IN ('g', 'ml'))"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "health_daily",
      checks: [
        #"(active_kcal >= 0)"#,
        #"(basal_kcal >= 0)"#,
        #"(source = 'apple_health')"#,
        #"(steps >= 0)"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "hrv_samples",
      checks: [
        #"((ms > 0) AND (ms < 1000))"#,
        #"(source = 'apple_health')"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "intake_entries",
      checks: [
        #"(dose > 0)"#,
        #"(routine IN ('am', 'pm', 'daily'))"#,
        #"(substance IN ('caffeine', 'nicotine', 'supplement'))"#,
      ],
      foreignKeys: [
        #"FOREIGN KEY ("product_id") REFERENCES "intake_products" ("id") ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED"#,
      ],
      unique: []
    ),
    Rules(
      table: "intake_products",
      checks: [
        #"((affects_sleep_hours IS NULL) OR ((affects_sleep_hours > 0) AND (affects_sleep_hours <= 24)))"#,
        #"((strength IS NULL) = (strength_unit IS NULL))"#,
        #"(default_dose > 0)"#,
        #"(strength >= 0)"#,
        #"(strength_unit IN ('mg', 'mg/ml', '%', 'µg', 'g'))"#,
        #"(substance IN ('caffeine', 'nicotine', 'supplement'))"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "intake_routine_items",
      checks: [
        #"(product_id IS NOT NULL) + (food_id IS NOT NULL) = 1"#,
        #"(routine IN ('am', 'pm', 'none'))"#,
      ],
      foreignKeys: [
        #"FOREIGN KEY ("food_id") REFERENCES "foods" ("id") ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED"#,
        #"FOREIGN KEY ("product_id") REFERENCES "intake_products" ("id") ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED"#,
      ],
      unique: [
        #"CREATE UNIQUE INDEX "intake_routine_items_user_id_routine_food_id_key" ON "intake_routine_items" ("user_id", "routine", "food_id")"#,
        #"CREATE UNIQUE INDEX "intake_routine_items_user_id_routine_product_id_key" ON "intake_routine_items" ("user_id", "routine", "product_id")"#,
      ]
    ),
    Rules(
      table: "intake_routine_schedules",
      checks: [
        #"(product_id IS NOT NULL) + (food_id IS NOT NULL) = 1"#,
        #"((every_days >= 1.5) AND (every_days <= 60))"#,
      ],
      foreignKeys: [
        #"FOREIGN KEY ("food_id") REFERENCES "foods" ("id") ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED"#,
        #"FOREIGN KEY ("product_id") REFERENCES "intake_products" ("id") ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED"#,
      ],
      unique: [
        #"CREATE UNIQUE INDEX "intake_routine_schedules_user_id_food_id_key" ON "intake_routine_schedules" ("user_id", "food_id")"#,
        #"CREATE UNIQUE INDEX "intake_routine_schedules_user_id_product_id_key" ON "intake_routine_schedules" ("user_id", "product_id")"#,
      ]
    ),
    Rules(
      table: "intake_routine_skips",
      checks: [
        #"(product_id IS NOT NULL) + (food_id IS NOT NULL) <= 1"#,
        #"(routine IN ('am', 'pm'))"#,
      ],
      foreignKeys: [
        #"FOREIGN KEY ("food_id") REFERENCES "foods" ("id") ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED"#,
        #"FOREIGN KEY ("product_id") REFERENCES "intake_products" ("id") ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED"#,
      ],
      unique: [
        #"CREATE UNIQUE INDEX "intake_routine_skips_user_id_routine_food_id_day_key" ON "intake_routine_skips" ("user_id", "routine", "food_id", "day")"#,
        #"CREATE UNIQUE INDEX "intake_routine_skips_user_id_routine_product_id_day_key" ON "intake_routine_skips" ("user_id", "routine", "product_id", "day")"#,
      ]
    ),
    Rules(
      table: "meal_items",
      checks: [
        #"(grams > 0)"#,
      ],
      foreignKeys: [
        #"FOREIGN KEY ("food_id") REFERENCES "foods" ("id") ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED"#,
        #"FOREIGN KEY ("meal_id") REFERENCES "meals" ("id") ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED"#,
      ],
      unique: []
    ),
    Rules(
      table: "meal_suggestions",
      checks: [
        #"(status IN ('accepted', 'declined'))"#,
      ],
      foreignKeys: [
        #"FOREIGN KEY ("meal_id") REFERENCES "meals" ("id") ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED"#,
      ],
      unique: []
    ),
    Rules(
      table: "meals",
      checks: [],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "nights",
      checks: [
        #"((end_at IS NULL) = (end_source IS NULL))"#,
        #"ended_at IS NULL OR julianday(ended_at) >= julianday(started_at)"#,
        #"end_at IS NULL OR julianday(end_at) >= julianday(started_at)"#,
        #"(end_source IN ('sleep', 'tap', 'auto', 'manual'))"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "nutrition_targets",
      checks: [
        #"(daily_kcal > 0)"#,
        #"(daily_protein_g > 0)"#,
        #"((deficit_kcal >= -1000) AND (deficit_kcal <= 1000))"#,
        #"(weekly_kcal > 0)"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "nutrition_targets_history",
      checks: [],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "oura_connection",
      checks: [],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "oura_daily",
      checks: [],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "photo_settings",
      checks: [
        #"(((photo_day_from IS NULL) = (photo_day_to IS NULL)) AND ((photo_day_to IS NULL) OR (photo_day_to > photo_day_from)))"#,
        #"cycle_start IS NULL OR strftime('%w', cycle_start) = '1'"#,
        #"(frequency IN ('biweekly', 'weekly', 'twice'))"#,
        #"reminder_time GLOB '[0-2][0-9]:[0-5][0-9]'"#,
        #"((reminder_weekday >= 1) AND (reminder_weekday <= 7))"#,
        #"((second_weekday >= 1) AND (second_weekday <= 7))"#,
        #"((frequency <> 'twice') OR (second_weekday <> reminder_weekday))"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "profile",
      checks: [
        #"accent_color GLOB '#[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]'"#,
        #"(caffeine_free_level IN ('conservative', 'normal', 'liberal'))"#,
        #"((caffeine_half_life_h >= 1) AND (caffeine_half_life_h <= 12))"#,
        #"((caffeine_half_life_own_h IS NULL) OR ((caffeine_half_life_own_h >= 1) AND (caffeine_half_life_own_h <= 24)))"#,
        #"(caffeine_half_life_source IN ('nights', 'average', 'own'))"#,
        #"((height_cm >= 100) AND (height_cm <= 250))"#,
        #"(sex IN ('female', 'male', 'intersex', 'unspecified'))"#,
        #"(((today_am_until >= 300) AND (today_am_until <= 1440)) AND ((today_am_until % 30) = 0))"#,
        #"(((today_pm_from >= 300) AND (today_pm_from <= 1410)) AND ((today_pm_from % 30) = 0))"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "profile_history",
      checks: [],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "progress_photos",
      checks: [
        #"(height > 0)"#,
        #"(width > 0)"#,
      ],
      foreignKeys: [],
      unique: [
        #"CREATE UNIQUE INDEX "progress_photos_path_key" ON "progress_photos" ("path")"#,
        #"CREATE UNIQUE INDEX "progress_photos_thumb_path_key" ON "progress_photos" ("thumb_path")"#,
      ]
    ),
    Rules(
      table: "resting_hr",
      checks: [
        #"((bpm >= 25) AND (bpm <= 150))"#,
        #"(source IN ('manual', 'apple_health'))"#,
      ],
      foreignKeys: [],
      unique: [
        #"CREATE UNIQUE INDEX "resting_hr_source_time_key" ON "resting_hr" ("user_id", "source", "measured_at")"#,
      ]
    ),
    Rules(
      table: "runs",
      checks: [
        #"(active_kcal >= 0)"#,
        #"(avg_hr > 0)"#,
        #"(distance_m > 0)"#,
        #"(duration_s > 0)"#,
        #"(max_hr > 0)"#,
        #"(source IN ('manual', 'apple_health', 'oura'))"#,
      ],
      foreignKeys: [],
      unique: [
        #"CREATE UNIQUE INDEX "runs_source_time_key" ON "runs" ("user_id", "source", "started_at")"#,
      ]
    ),
    Rules(
      table: "sets",
      checks: [
        #"(reps >= 0)"#,
        #"((rir >= 0) AND (rir <= 5))"#,
        #"(weight_kg >= 0)"#,
      ],
      foreignKeys: [
        #"FOREIGN KEY ("exercise_id") REFERENCES "exercises" ("id") ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED"#,
        #"FOREIGN KEY ("session_id") REFERENCES "workout_sessions" ("id") ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED"#,
      ],
      unique: []
    ),
    Rules(
      table: "sleep_segments",
      checks: [
        #"julianday(end_at) > julianday(start_at)"#,
        #"(source = 'apple_health')"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "template_exercises",
      checks: [],
      foreignKeys: [
        #"FOREIGN KEY ("exercise_id") REFERENCES "exercises" ("id") ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED"#,
        #"FOREIGN KEY ("template_id") REFERENCES "workout_templates" ("id") ON DELETE CASCADE DEFERRABLE INITIALLY DEFERRED"#,
      ],
      unique: []
    ),
    Rules(
      table: "watch_readings",
      checks: [
        #"(kind IN ('vo2_max', 'breathing_rate', 'wrist_temperature'))"#,
        #"(value > 0)"#,
      ],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "workout_sessions",
      checks: [],
      foreignKeys: [
        #"FOREIGN KEY ("template_id") REFERENCES "workout_templates" ("id") ON DELETE SET NULL DEFERRABLE INITIALLY DEFERRED"#,
      ],
      unique: []
    ),
    Rules(
      table: "workout_templates",
      checks: [],
      foreignKeys: [],
      unique: []
    ),
    Rules(
      table: "workouts",
      checks: [
        #"(active_kcal >= 0)"#,
        #"(avg_hr > 0)"#,
        #"(distance_m >= 0)"#,
        #"(duration_s > 0)"#,
        #"(max_hr > 0)"#,
        #"(source IN ('manual', 'apple_health', 'oura'))"#,
      ],
      foreignKeys: [],
      unique: [
        #"CREATE UNIQUE INDEX "workouts_source_time_key" ON "workouts" ("user_id", "source", "started_at")"#,
      ]
    ),
  ]

  /// foods_history and intake_products_history, as on the server.
  static let historyTables: [String] = [
    #"CREATE TABLE "foods_history" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "food_id" TEXT NOT NULL, "replaced_at" TEXT NOT NULL, "data" TEXT NOT NULL, PRIMARY KEY ("id"))"#,
    #"CREATE TABLE "intake_products_history" ("id" TEXT NOT NULL, "user_id" TEXT NOT NULL, "product_id" TEXT NOT NULL, "replaced_at" TEXT NOT NULL, "data" TEXT NOT NULL, PRIMARY KEY ("id"))"#,
  ]

  /// stamp_deleted_at, keep_version, keep_skip_names (foods, intake_products),
  /// keep_history (profile, nutrition_targets), freeze_session_exercises.
  static let triggers: [String] = [
    #"CREATE TRIGGER foods_deleted_at AFTER UPDATE OF archived ON "foods" WHEN NEW.archived IS NOT OLD.archived BEGIN UPDATE "foods" SET deleted_at = CASE WHEN NEW.archived THEN strftime('%Y-%m-%dT%H:%M:%fZ', 'now') ELSE NULL END WHERE id = NEW.id; END"#,
    #"CREATE TRIGGER foods_history AFTER UPDATE ON "foods" WHEN OLD."id" IS NOT NEW."id" OR OLD."user_id" IS NOT NEW."user_id" OR OLD."name" IS NOT NEW."name" OR OLD."kcal_100g" IS NOT NEW."kcal_100g" OR OLD."protein_100g" IS NOT NEW."protein_100g" OR OLD."carbs_100g" IS NOT NEW."carbs_100g" OR OLD."fat_100g" IS NOT NEW."fat_100g" OR OLD."fiber_100g" IS NOT NEW."fiber_100g" OR OLD."created_at" IS NOT NEW."created_at" OR OLD."unit" IS NOT NEW."unit" OR json(OLD."micros") IS NOT json(NEW."micros") OR OLD."substance" IS NOT NEW."substance" OR OLD."abv" IS NOT NEW."abv" OR OLD."serving" IS NOT NEW."serving" OR OLD."kcal_auto" IS NOT NEW."kcal_auto" OR json(OLD."recipe") IS NOT json(NEW."recipe") OR OLD."barcode" IS NOT NEW."barcode" OR OLD."catalog_source" IS NOT NEW."catalog_source" OR OLD."brand" IS NOT NEW."brand" BEGIN INSERT INTO "foods_history" (id, user_id, food_id, replaced_at, data) VALUES (lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || substr(hex(randomblob(2)), 2) || '-' || substr('89ab', 1 + (abs(random()) % 4), 1) || substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6))), OLD.user_id, OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), json_object('id', OLD."id", 'user_id', OLD."user_id", 'name', OLD."name", 'kcal_100g', OLD."kcal_100g", 'protein_100g', OLD."protein_100g", 'carbs_100g', OLD."carbs_100g", 'fat_100g', OLD."fat_100g", 'fiber_100g', OLD."fiber_100g", 'default_grams', OLD."default_grams", 'archived', json(CASE WHEN OLD."archived" IS NULL THEN NULL WHEN OLD."archived" THEN 'true' ELSE 'false' END), 'created_at', OLD."created_at", 'unit', OLD."unit", 'micros', json(OLD."micros"), 'substance', OLD."substance", 'abv', OLD."abv", 'serving', OLD."serving", 'kcal_auto', json(CASE WHEN OLD."kcal_auto" IS NULL THEN NULL WHEN OLD."kcal_auto" THEN 'true' ELSE 'false' END), 'deleted_at', OLD."deleted_at", 'updated_at', OLD."updated_at", 'recipe', json(OLD."recipe"), 'barcode', OLD."barcode", 'catalog_source', OLD."catalog_source", 'brand', OLD."brand", 'affects_sleep_hours', OLD."affects_sleep_hours", 'in_insights', json(CASE WHEN OLD."in_insights" IS NULL THEN NULL WHEN OLD."in_insights" THEN 'true' ELSE 'false' END))); END"#,
    #"CREATE TRIGGER foods_keep_skip_names BEFORE DELETE ON "foods" BEGIN UPDATE intake_routine_skips SET name = OLD.name WHERE food_id = OLD.id; END"#,
    #"CREATE TRIGGER intake_products_deleted_at AFTER UPDATE OF archived ON "intake_products" WHEN NEW.archived IS NOT OLD.archived BEGIN UPDATE "intake_products" SET deleted_at = CASE WHEN NEW.archived THEN strftime('%Y-%m-%dT%H:%M:%fZ', 'now') ELSE NULL END WHERE id = NEW.id; END"#,
    #"CREATE TRIGGER intake_products_history AFTER UPDATE ON "intake_products" WHEN OLD."id" IS NOT NEW."id" OR OLD."user_id" IS NOT NEW."user_id" OR OLD."substance" IS NOT NEW."substance" OR OLD."name" IS NOT NEW."name" OR OLD."unit" IS NOT NEW."unit" OR OLD."default_dose" IS NOT NEW."default_dose" OR json(OLD."content") IS NOT json(NEW."content") OR OLD."strength" IS NOT NEW."strength" OR OLD."strength_unit" IS NOT NEW."strength_unit" OR OLD."created_at" IS NOT NEW."created_at" BEGIN INSERT INTO "intake_products_history" (id, user_id, product_id, replaced_at, data) VALUES (lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || substr(hex(randomblob(2)), 2) || '-' || substr('89ab', 1 + (abs(random()) % 4), 1) || substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6))), OLD.user_id, OLD.id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), json_object('id', OLD."id", 'user_id', OLD."user_id", 'substance', OLD."substance", 'name', OLD."name", 'unit', OLD."unit", 'default_dose', OLD."default_dose", 'content', json(OLD."content"), 'strength', OLD."strength", 'strength_unit', OLD."strength_unit", 'archived', json(CASE WHEN OLD."archived" IS NULL THEN NULL WHEN OLD."archived" THEN 'true' ELSE 'false' END), 'position', OLD."position", 'created_at', OLD."created_at", 'deleted_at', OLD."deleted_at", 'updated_at', OLD."updated_at", 'affects_sleep_hours', OLD."affects_sleep_hours", 'in_insights', json(CASE WHEN OLD."in_insights" IS NULL THEN NULL WHEN OLD."in_insights" THEN 'true' ELSE 'false' END))); END"#,
    #"CREATE TRIGGER intake_products_keep_skip_names BEFORE DELETE ON "intake_products" BEGIN UPDATE intake_routine_skips SET name = OLD.name WHERE product_id = OLD.id; END"#,
    #"CREATE TRIGGER profile_history_insert AFTER INSERT ON "profile" BEGIN INSERT INTO "profile_history" (id, user_id, changed_at, data, updated_at, change_xid) VALUES (lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || substr(hex(randomblob(2)), 2) || '-' || substr('89ab', 1 + (abs(random()) % 4), 1) || substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6))), NEW.user_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), json_object('user_id', NEW."user_id", 'sex', NEW."sex", 'birth_date', NEW."birth_date", 'height_cm', NEW."height_cm", 'show_micros_missing', json(CASE WHEN NEW."show_micros_missing" IS NULL THEN NULL WHEN NEW."show_micros_missing" THEN 'true' ELSE 'false' END), 'updated_at', NEW."updated_at", 'caffeine_half_life_h', NEW."caffeine_half_life_h", 'caffeine_half_life_at', NEW."caffeine_half_life_at", 'rest_after_last_set', json(CASE WHEN NEW."rest_after_last_set" IS NULL THEN NULL WHEN NEW."rest_after_last_set" THEN 'true' ELSE 'false' END), 'today_am', json(CASE WHEN NEW."today_am" IS NULL THEN NULL WHEN NEW."today_am" THEN 'true' ELSE 'false' END), 'today_am_until', NEW."today_am_until", 'today_pm', json(CASE WHEN NEW."today_pm" IS NULL THEN NULL WHEN NEW."today_pm" THEN 'true' ELSE 'false' END), 'today_pm_from', NEW."today_pm_from", 'show_caffeine', json(CASE WHEN NEW."show_caffeine" IS NULL THEN NULL WHEN NEW."show_caffeine" THEN 'true' ELSE 'false' END), 'show_nicotine', json(CASE WHEN NEW."show_nicotine" IS NULL THEN NULL WHEN NEW."show_nicotine" THEN 'true' ELSE 'false' END), 'show_night_out', json(CASE WHEN NEW."show_night_out" IS NULL THEN NULL WHEN NEW."show_night_out" THEN 'true' ELSE 'false' END), 'supplement_daily', json(CASE WHEN NEW."supplement_daily" IS NULL THEN NULL WHEN NEW."supplement_daily" THEN 'true' ELSE 'false' END), 'accent_color', NEW."accent_color", 'alcohol_on_substances', json(CASE WHEN NEW."alcohol_on_substances" IS NULL THEN NULL WHEN NEW."alcohol_on_substances" THEN 'true' ELSE 'false' END), 'show_rir', json(CASE WHEN NEW."show_rir" IS NULL THEN NULL WHEN NEW."show_rir" THEN 'true' ELSE 'false' END), 'show_supplements', json(CASE WHEN NEW."show_supplements" IS NULL THEN NULL WHEN NEW."show_supplements" THEN 'true' ELSE 'false' END), 'show_photos', json(CASE WHEN NEW."show_photos" IS NULL THEN NULL WHEN NEW."show_photos" THEN 'true' ELSE 'false' END), 'show_blood_pressure', json(CASE WHEN NEW."show_blood_pressure" IS NULL THEN NULL WHEN NEW."show_blood_pressure" THEN 'true' ELSE 'false' END), 'caffeine_free_level', NEW."caffeine_free_level", 'caffeine_half_life_source', NEW."caffeine_half_life_source", 'caffeine_half_life_own_h', NEW."caffeine_half_life_own_h"), strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), 0); END"#,
    #"CREATE TRIGGER profile_history_update AFTER UPDATE ON "profile" WHEN OLD."user_id" IS NOT NEW."user_id" OR OLD."sex" IS NOT NEW."sex" OR OLD."birth_date" IS NOT NEW."birth_date" OR OLD."height_cm" IS NOT NEW."height_cm" OR OLD."show_micros_missing" IS NOT NEW."show_micros_missing" OR OLD."caffeine_half_life_h" IS NOT NEW."caffeine_half_life_h" OR OLD."caffeine_half_life_at" IS NOT NEW."caffeine_half_life_at" OR OLD."rest_after_last_set" IS NOT NEW."rest_after_last_set" OR OLD."today_am" IS NOT NEW."today_am" OR OLD."today_am_until" IS NOT NEW."today_am_until" OR OLD."today_pm" IS NOT NEW."today_pm" OR OLD."today_pm_from" IS NOT NEW."today_pm_from" OR OLD."show_caffeine" IS NOT NEW."show_caffeine" OR OLD."show_nicotine" IS NOT NEW."show_nicotine" OR OLD."show_night_out" IS NOT NEW."show_night_out" OR OLD."supplement_daily" IS NOT NEW."supplement_daily" OR OLD."accent_color" IS NOT NEW."accent_color" OR OLD."alcohol_on_substances" IS NOT NEW."alcohol_on_substances" OR OLD."show_rir" IS NOT NEW."show_rir" OR OLD."show_supplements" IS NOT NEW."show_supplements" OR OLD."show_photos" IS NOT NEW."show_photos" OR OLD."show_blood_pressure" IS NOT NEW."show_blood_pressure" OR OLD."caffeine_free_level" IS NOT NEW."caffeine_free_level" OR OLD."caffeine_half_life_source" IS NOT NEW."caffeine_half_life_source" OR OLD."caffeine_half_life_own_h" IS NOT NEW."caffeine_half_life_own_h" BEGIN INSERT INTO "profile_history" (id, user_id, changed_at, data, updated_at, change_xid) VALUES (lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || substr(hex(randomblob(2)), 2) || '-' || substr('89ab', 1 + (abs(random()) % 4), 1) || substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6))), NEW.user_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), json_object('user_id', NEW."user_id", 'sex', NEW."sex", 'birth_date', NEW."birth_date", 'height_cm', NEW."height_cm", 'show_micros_missing', json(CASE WHEN NEW."show_micros_missing" IS NULL THEN NULL WHEN NEW."show_micros_missing" THEN 'true' ELSE 'false' END), 'updated_at', NEW."updated_at", 'caffeine_half_life_h', NEW."caffeine_half_life_h", 'caffeine_half_life_at', NEW."caffeine_half_life_at", 'rest_after_last_set', json(CASE WHEN NEW."rest_after_last_set" IS NULL THEN NULL WHEN NEW."rest_after_last_set" THEN 'true' ELSE 'false' END), 'today_am', json(CASE WHEN NEW."today_am" IS NULL THEN NULL WHEN NEW."today_am" THEN 'true' ELSE 'false' END), 'today_am_until', NEW."today_am_until", 'today_pm', json(CASE WHEN NEW."today_pm" IS NULL THEN NULL WHEN NEW."today_pm" THEN 'true' ELSE 'false' END), 'today_pm_from', NEW."today_pm_from", 'show_caffeine', json(CASE WHEN NEW."show_caffeine" IS NULL THEN NULL WHEN NEW."show_caffeine" THEN 'true' ELSE 'false' END), 'show_nicotine', json(CASE WHEN NEW."show_nicotine" IS NULL THEN NULL WHEN NEW."show_nicotine" THEN 'true' ELSE 'false' END), 'show_night_out', json(CASE WHEN NEW."show_night_out" IS NULL THEN NULL WHEN NEW."show_night_out" THEN 'true' ELSE 'false' END), 'supplement_daily', json(CASE WHEN NEW."supplement_daily" IS NULL THEN NULL WHEN NEW."supplement_daily" THEN 'true' ELSE 'false' END), 'accent_color', NEW."accent_color", 'alcohol_on_substances', json(CASE WHEN NEW."alcohol_on_substances" IS NULL THEN NULL WHEN NEW."alcohol_on_substances" THEN 'true' ELSE 'false' END), 'show_rir', json(CASE WHEN NEW."show_rir" IS NULL THEN NULL WHEN NEW."show_rir" THEN 'true' ELSE 'false' END), 'show_supplements', json(CASE WHEN NEW."show_supplements" IS NULL THEN NULL WHEN NEW."show_supplements" THEN 'true' ELSE 'false' END), 'show_photos', json(CASE WHEN NEW."show_photos" IS NULL THEN NULL WHEN NEW."show_photos" THEN 'true' ELSE 'false' END), 'show_blood_pressure', json(CASE WHEN NEW."show_blood_pressure" IS NULL THEN NULL WHEN NEW."show_blood_pressure" THEN 'true' ELSE 'false' END), 'caffeine_free_level', NEW."caffeine_free_level", 'caffeine_half_life_source', NEW."caffeine_half_life_source", 'caffeine_half_life_own_h', NEW."caffeine_half_life_own_h"), strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), 0); END"#,
    #"CREATE TRIGGER nutrition_targets_history_insert AFTER INSERT ON "nutrition_targets" BEGIN INSERT INTO "nutrition_targets_history" (id, user_id, changed_at, data, updated_at, change_xid) VALUES (lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || substr(hex(randomblob(2)), 2) || '-' || substr('89ab', 1 + (abs(random()) % 4), 1) || substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6))), NEW.user_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), json_object('user_id', NEW."user_id", 'daily_kcal', NEW."daily_kcal", 'weekly_kcal', NEW."weekly_kcal", 'daily_protein_g', NEW."daily_protein_g", 'updated_at', NEW."updated_at", 'deficit_kcal', NEW."deficit_kcal"), strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), 0); END"#,
    #"CREATE TRIGGER nutrition_targets_history_update AFTER UPDATE ON "nutrition_targets" WHEN OLD."user_id" IS NOT NEW."user_id" OR OLD."daily_kcal" IS NOT NEW."daily_kcal" OR OLD."weekly_kcal" IS NOT NEW."weekly_kcal" OR OLD."daily_protein_g" IS NOT NEW."daily_protein_g" OR OLD."deficit_kcal" IS NOT NEW."deficit_kcal" BEGIN INSERT INTO "nutrition_targets_history" (id, user_id, changed_at, data, updated_at, change_xid) VALUES (lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || substr(hex(randomblob(2)), 2) || '-' || substr('89ab', 1 + (abs(random()) % 4), 1) || substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6))), NEW.user_id, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), json_object('user_id', NEW."user_id", 'daily_kcal', NEW."daily_kcal", 'weekly_kcal', NEW."weekly_kcal", 'daily_protein_g', NEW."daily_protein_g", 'updated_at', NEW."updated_at", 'deficit_kcal', NEW."deficit_kcal"), strftime('%Y-%m-%dT%H:%M:%fZ', 'now'), 0); END"#,
    #"CREATE TRIGGER template_exercises_freeze_insert BEFORE INSERT ON "template_exercises" BEGIN UPDATE workout_sessions SET exercise_ids = (SELECT json_group_array(exercise_id) FROM (SELECT exercise_id FROM template_exercises WHERE template_id = NEW.template_id ORDER BY position, id)) WHERE template_id = NEW.template_id AND exercise_ids IS NULL; END"#,
    #"CREATE TRIGGER template_exercises_freeze_update BEFORE UPDATE ON "template_exercises" BEGIN UPDATE workout_sessions SET exercise_ids = (SELECT json_group_array(exercise_id) FROM (SELECT exercise_id FROM template_exercises WHERE template_id = NEW.template_id ORDER BY position, id)) WHERE template_id = NEW.template_id AND exercise_ids IS NULL; END"#,
    #"CREATE TRIGGER template_exercises_freeze_delete BEFORE DELETE ON "template_exercises" BEGIN UPDATE workout_sessions SET exercise_ids = (SELECT json_group_array(exercise_id) FROM (SELECT exercise_id FROM template_exercises WHERE template_id = OLD.template_id ORDER BY position, id)) WHERE template_id = OLD.template_id AND exercise_ids IS NULL; END"#,
  ]
}
