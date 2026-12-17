-- Phase 4: resting heart rate from Apple Health (runs and body_weights
-- already exist with unique (user, source, time) keys for idempotent upserts).

create table public.resting_hr (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid()
                 references auth.users (id) on delete cascade,
  measured_at  timestamptz not null,
  bpm          int not null check (bpm between 25 and 150),
  source       text not null default 'apple_health'
                 check (source in ('manual', 'apple_health')),
  created_at   timestamptz not null default now()
);

create unique index resting_hr_source_time_key
  on public.resting_hr (user_id, source, measured_at);

alter table public.resting_hr enable row level security;

create policy "own rows" on public.resting_hr
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create index runs_user_time_idx on public.runs (user_id, started_at desc);
