-- Phase 10: profile (NNR group, resting-burn fallback, display prefs) and
-- Apple Watch as an alternative to Oura for sleep, HRV and daily activity.
-- Source priority is applied when reading (lib/metrics/sources.ts), never
-- by mixing rows: Oura first for sleep/recovery, Watch first for activity.

-- One row per user.
create table public.profile (
  user_id              uuid primary key default auth.uid()
                         references auth.users (id) on delete cascade,
  sex                  text check (sex in ('female', 'male')),  -- biological sex at birth (NNR reference values)
  birth_date           date,
  height_cm            numeric(4, 1) check (height_cm between 100 and 250),
  show_micros_missing  boolean not null default false,
  updated_at           timestamptz not null default now()
);
alter table public.profile enable row level security;
create policy "own row" on public.profile
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Apple Health sleep analysis segments (In Bed / Core / Deep / REM / Awake…).
-- Nights are built from these on read (lib/metrics/sleep.ts).
create table public.sleep_segments (
  user_id   uuid not null default auth.uid()
              references auth.users (id) on delete cascade,
  source    text not null default 'apple_health' check (source in ('apple_health')),
  start_at  timestamptz not null,
  end_at    timestamptz not null check (end_at > start_at),
  stage     text not null,   -- in_bed | asleep | core | deep | rem | awake
  primary key (user_id, source, start_at, stage)
);
create index sleep_segments_user_time_idx on public.sleep_segments (user_id, start_at desc);
alter table public.sleep_segments enable row level security;
create policy "own rows" on public.sleep_segments
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Apple Watch HRV (SDNN, ms). Not comparable with Oura's RMSSD, so the two
-- are never mixed in one baseline.
create table public.hrv_samples (
  user_id      uuid not null default auth.uid()
                 references auth.users (id) on delete cascade,
  source       text not null default 'apple_health' check (source in ('apple_health')),
  measured_at  timestamptz not null,
  ms           numeric(6, 1) not null check (ms > 0 and ms < 1000),
  primary key (user_id, source, measured_at)
);
alter table public.hrv_samples enable row level security;
create policy "own rows" on public.hrv_samples
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Daily activity totals from the Watch (steps, active and resting energy).
-- synced_at shows how fresh today's numbers are.
create table public.health_daily (
  user_id      uuid not null default auth.uid()
                 references auth.users (id) on delete cascade,
  source       text not null default 'apple_health' check (source in ('apple_health')),
  day          date not null,
  steps        int check (steps >= 0),
  active_kcal  int check (active_kcal >= 0),
  basal_kcal   int check (basal_kcal >= 0),
  synced_at    timestamptz not null default now(),
  primary key (user_id, source, day)
);
alter table public.health_daily enable row level security;
create policy "own rows" on public.health_daily
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
