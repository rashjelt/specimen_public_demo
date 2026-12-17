-- Calorie goal = maintenance − deficit + half of extra activity. The fixed
-- daily_kcal stays as the fallback until maintenance can be estimated; the
-- weekly override is no longer used (the week adds up each day's goal).
-- RLS on nutrition_targets applies.
alter table public.nutrition_targets
  add column deficit_kcal int not null default 300
    check (deficit_kcal between 0 and 1000);

-- Oura sync while the app is open: a short lease so two open screens (or
-- the cron) never sync at the same time. Written by the service role only.
alter table public.oura_connection
  add column sync_started_at timestamptz;
