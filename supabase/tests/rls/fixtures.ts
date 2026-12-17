/**
 * One minimal valid row per public table for the two-user RLS test, in
 * foreign-key order (a parent before its children), and what the owner may
 * do with their own rows. Every table in `public` must be listed here: the
 * test fails on a table without a fixture, so a new table can't slip past it.
 */

export type Op = "select" | "insert" | "update" | "delete";

/** The owner's ids, so a child row can point at its parent. */
export type Ids = Record<string, string>;

export type Fixture = {
  table: string;
  /** What the owner may do (plan answer 4a): anything else must be refused, also for the owner. */
  owner: Op[];
  /** The primary key's columns (or other columns that find the row, where a key column is JSON). */
  key: string[];
  /** Row `n` (1 or 2) for `user`; `ids` holds the owner's row 1 id per table. */
  row(user: string, n: number, ids: Ids): Record<string, unknown>;
};

const ALL: Op[] = ["select", "insert", "update", "delete"];
const day = (n: number) => `2026-01-0${n}`;
const at = (n: number) => `2026-01-0${n}T08:00:00Z`;

/** A uuid per table and row, fixed for one run (made by the test). */
export const id = (ids: Ids, table: string, n: number) => ids[`${table}#${n}`];

export const FIXTURES: Fixture[] = [
  // Parents first.
  { table: "foods", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "foods", n), user_id: u, name: `RLS food ${n}`, kcal_100g: 100 }) },
  { table: "meals", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "meals", n), user_id: u, name: `RLS meal ${n}` }) },
  { table: "food_entries", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "food_entries", n), user_id: u, day: day(n), name: `RLS entry ${n}` }) },
  { table: "intake_products", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "intake_products", n), user_id: u, substance: "supplement", name: `RLS product ${n}`, unit: "mg" }) },
  { table: "exercises", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "exercises", n), user_id: u, name: `RLS exercise ${n}`, muscle_group: "Chest", equipment: "Barbell" }) },
  { table: "workout_templates", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "workout_templates", n), user_id: u, name: `RLS template ${n}` }) },
  { table: "workout_sessions", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "workout_sessions", n), user_id: u }) },
  // Children.
  { table: "food_entry_items", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "food_entry_items", n), user_id: u, entry_id: id(i, "food_entries", 1), name: "RLS item", grams: 100, kcal_100g: 100, protein_100g: 10, carbs_100g: 10, fat_100g: 1 }) },
  { table: "meal_items", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "meal_items", n), user_id: u, meal_id: id(i, "meals", 1), food_id: id(i, "foods", 1), grams: 100 }) },
  { table: "meal_suggestions", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "meal_suggestions", n), user_id: u, day: day(n), status: "declined", name: "RLS suggestion", items: [], kcal: 500, protein_g: 30 }) },
  { table: "intake_entries", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "intake_entries", n), user_id: u, substance: "supplement", name: "RLS dose", unit: "mg", dose: 100, taken_at: at(n) }) },
  { table: "intake_routine_items", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "intake_routine_items", n), user_id: u, routine: n === 1 ? "am" : "pm", product_id: id(i, "intake_products", 1) }) },
  { table: "intake_routine_schedules", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "intake_routine_schedules", n), user_id: u, every_days: 2, start_day: day(n), product_id: id(i, "intake_products", 1) }) },
  { table: "intake_routine_skips", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "intake_routine_skips", n), user_id: u, routine: "am", day: day(n) }) },
  { table: "template_exercises", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "template_exercises", n), user_id: u, template_id: id(i, "workout_templates", 1), exercise_id: id(i, "exercises", 1) }) },
  { table: "sets", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "sets", n), user_id: u, session_id: id(i, "workout_sessions", 1), exercise_id: id(i, "exercises", 1), reps: 8, weight_kg: 60 }) },
  // One row per user or per user and day.
  { table: "profile", owner: ALL, key: ["user_id"], row: (u) => ({ user_id: u }) },
  { table: "nutrition_targets", owner: ALL, key: ["user_id"], row: (u) => ({ user_id: u }) },
  { table: "photo_settings", owner: ALL, key: ["user_id"], row: (u) => ({ user_id: u }) },
  { table: "daily_goals", owner: ALL, key: ["user_id", "day"], row: (u, n) => ({ user_id: u, day: day(n), kind: "fixed", total_kcal: 2000, baseline_kcal: 2000, activity_kcal: 0, deficit_kcal: 0 }) },
  { table: "food_day_marks", owner: ALL, key: ["user_id", "day"], row: (u, n) => ({ user_id: u, day: day(n), status: "fasted" }) },
  { table: "health_daily", owner: ALL, key: ["user_id", "source", "day"], row: (u, n) => ({ user_id: u, source: "apple_health", day: day(n) }) },
  { table: "hrv_samples", owner: ALL, key: ["user_id", "source", "measured_at"], row: (u, n) => ({ user_id: u, source: "apple_health", measured_at: at(n), ms: 50 }) },
  { table: "sleep_segments", owner: ALL, key: ["user_id", "source", "start_at", "stage"], row: (u, n) => ({ user_id: u, source: "apple_health", start_at: at(n), end_at: `2026-01-0${n}T09:00:00Z`, stage: "deep" }) },
  // Logged readings.
  { table: "blood_pressure_readings", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "blood_pressure_readings", n), user_id: u, measured_at: at(n), systolic: 120, diastolic: 80 }) },
  { table: "body_weights", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "body_weights", n), user_id: u, kg: 80 }) },
  { table: "resting_hr", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "resting_hr", n), user_id: u, measured_at: at(n), bpm: 55 }) },
  { table: "runs", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "runs", n), user_id: u, started_at: at(n), distance_m: 5000, duration_s: 1800 }) },
  { table: "workouts", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "workouts", n), user_id: u, source: "manual", kind: "cardio", activity: "walk", started_at: at(n), duration_s: 1800 }) },
  { table: "watch_readings", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "watch_readings", n), user_id: u, kind: "vo2_max", measured_at: at(n), value: 45 }) },
  { table: "nights", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "nights", n), user_id: u, day: day(n), started_at: at(n) }) },
  { table: "progress_photos", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "progress_photos", n), user_id: u, day: day(n), pose: "front", path: `${u}/rls-${n}.jpg`, thumb_path: `${u}/rls-${n}-thumb.jpg`, width: 10, height: 10 }) },
  { table: "oura_documents", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "oura_documents", n), user_id: u, kind: "sleep", oura_id: `rls-${n}`, data: {} }) },
  // History: the owner may read and add, never change or remove (keep everything),
  // except nutrition_targets_history and profile_history, whose policies are
  // `for all`: the owner may change and remove them too (local-first step 6 drops both).
  { table: "foods_history", owner: ["select", "insert"], key: ["id"], row: (u, n, i) => ({ id: id(i, "foods_history", n), user_id: u, food_id: id(i, "foods", 1), data: {} }) },
  { table: "intake_products_history", owner: ["select", "insert"], key: ["id"], row: (u, n, i) => ({ id: id(i, "intake_products_history", n), user_id: u, product_id: id(i, "intake_products", 1), data: {} }) },
  { table: "nutrition_targets_history", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "nutrition_targets_history", n), user_id: u, data: {} }) },
  { table: "profile_history", owner: ALL, key: ["id"], row: (u, n, i) => ({ id: id(i, "profile_history", n), user_id: u, data: {} }) },
  // Written by triggers or the Edge Function: the owner only reads.
  { table: "deleted_records", owner: ["select"], key: ["table_name", "change_xid"], row: (u, n) => ({ user_id: u, table_name: `rls_test_${u}`, pk: { n }, change_xid: n }) },
  { table: "sync_horizon", owner: ["select"], key: ["user_id"], row: (u) => ({ user_id: u, pruned_through: 1 }) },
  { table: "oura_connection", owner: ["select"], key: ["user_id"], row: (u) => ({ user_id: u }) },
  { table: "oura_daily", owner: ["select"], key: ["user_id", "day"], row: (u, n) => ({ user_id: u, day: day(n) }) },
  // The Edge Function's own: no one but the service role.
  { table: "oura_tokens", owner: [], key: ["user_id"], row: (u) => ({ user_id: u, access_token: "rls-test", refresh_token: "rls-test", expires_at: at(1) }) },
  { table: "oura_oauth_states", owner: [], key: ["state"], row: (u, n) => ({ state: `rls-${u}-${n}`, user_id: u, code_verifier: "rls-test", redirect_uri: "http://127.0.0.1/rls" }) },
];

/**
 * Every private bucket, with the owner's folder rule: `<user id>/<file>`.
 * progress-photos has no update policy (the app never overwrites a photo);
 * backups has one (each backup goes over the account's one file).
 */
export const BUCKETS = [
  { id: "backups", owner: ["select", "insert", "update", "delete"] as Op[], contentType: "application/octet-stream" },
  { id: "progress-photos", owner: ["select", "insert", "delete"] as Op[], contentType: "image/jpeg" },
];
