-- Food → Suggest a meal: the evening activity estimate and its accuracy
-- record. All additive; the app works without it (the feature stays off).

-- Oura activity by half hour, from Oura's per-minute MET series
-- (lib/oura/map.ts `activityHalfHours`):
--   { "rest": [48], "active": [48] } = MET-minutes above resting per half
--   hour from 04:00 local, for minutes Oura classes as rest/inactive and as
--   low/medium/high activity.
-- activity_through = where the day's minute data ends (today: the ring's
-- last sync), where the evening estimate starts.
alter table public.oura_daily
  add column activity_halfhours jsonb,
  add column activity_through   timestamptz;

-- When the one-time pull of 120 days of Oura history ran (null = not yet).
alter table public.oura_connection
  add column activity_backfill_at timestamptz;

-- Accepted and declined suggestions. An accepted one keeps the evening
-- estimate it used, so the next day the app can check it against Oura's
-- final count (lib/metrics/evening.ts). Declines make a meal rank lower
-- for 14 days.
create table public.meal_suggestions (
  id                uuid primary key,  -- client-generated: an offline retry can't insert twice
  user_id           uuid not null default auth.uid()
                      references auth.users (id) on delete cascade,
  created_at        timestamptz not null default now(),
  day               date not null,     -- food day
  status            text not null check (status in ('accepted', 'declined')),
  meal_id           uuid references public.meals (id) on delete set null,
  entry_id          uuid,              -- the logged meal; no FK, an offline log may arrive later
  name              text not null,
  items             jsonb not null,    -- [{ "food_id", "grams" }]
  kcal              numeric(6, 1) not null,
  protein_g         numeric(5, 1) not null,
  kcal_left         numeric(6, 1),     -- goal by bedtime − eaten, when suggested
  protein_left_g    numeric(5, 1),
  -- The evening estimate shown (null when there was none).
  activity_through  timestamptz,       -- where Oura's minute data ended
  active_so_far     int,               -- Oura's active kcal for the day at that moment
  bedtime_min       int,               -- usual bedtime, minutes after noon
  expected_raw      int,               -- mean of your evenings
  correction        int,               -- bias correction added to it
  goal_by_bedtime   int
);
create index meal_suggestions_user_day on public.meal_suggestions (user_id, day);
alter table public.meal_suggestions enable row level security;
create policy "own rows" on public.meal_suggestions
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
