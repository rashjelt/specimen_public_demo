-- Activity sources: daily totals from Oura (worn 24/7), workout detail from
-- Apple Watch (via the Health Shortcut), Oura workouts as the fallback.

-- Oura daily total burn (BMR + activity) for "eaten vs burned".
alter table public.oura_daily add column total_kcal int;

-- Runs: Oura may be a source too; keep the Watch's extra detail.
alter table public.runs drop constraint if exists runs_source_check;
alter table public.runs add constraint runs_source_check
  check (source in ('manual', 'apple_health', 'oura'));
alter table public.runs
  add column active_kcal int check (active_kcal >= 0),
  add column max_hr      int check (max_hr > 0),
  add column ended_at    timestamptz;

-- Every other workout (strength, walking, cycling, HIIT…).
create table public.workouts (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid()
                 references auth.users (id) on delete cascade,
  source       text not null check (source in ('manual', 'apple_health', 'oura')),
  kind         text not null,          -- strength | walking | cycling | hiit | other
  activity     text not null,          -- the source's own name, e.g. "Traditional Strength Training"
  started_at   timestamptz not null,
  ended_at     timestamptz,
  duration_s   int not null check (duration_s > 0),
  distance_m   int check (distance_m >= 0),
  active_kcal  int check (active_kcal >= 0),
  avg_hr       int check (avg_hr > 0),
  max_hr       int check (max_hr > 0),
  intensity    text,                   -- Oura: easy | moderate | hard
  created_at   timestamptz not null default now()
);
create unique index workouts_source_time_key on public.workouts (user_id, source, started_at);
create index workouts_user_time_idx on public.workouts (user_id, started_at desc);

alter table public.workouts enable row level security;
create policy "own rows" on public.workouts
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
