-- Phase 14 — keep everything (your brief and answers, 2026-10-23; plan in
-- docs/phase-14-keep-everything.md). Every Oura record as sent, the time of
-- each set and session, the plan a session used, every change to targets
-- and profile, and the calorie goal you saw each day. Nothing reads these
-- yet: they keep later features open. Same single-user pattern: user_id
-- defaults to auth.uid(), RLS per row.

-- Oura: one row per record, unchanged. -------------------------------------
create table public.oura_documents (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid()
                references auth.users (id) on delete cascade,
  -- The API's collection: sleep, daily_activity, heartrate_day, …
  kind        text not null,
  -- Oura's id; heart rate: the day; personal_info: "personal_info".
  oura_id     text not null,
  day         date,
  start_at    timestamptz,
  end_at      timestamptz,
  data        jsonb not null,
  synced_at   timestamptz not null default now(),
  unique (user_id, kind, oura_id)
);

create index oura_documents_kind_day_idx on public.oura_documents (user_id, kind, day);

alter table public.oura_documents enable row level security;

create policy "own rows" on public.oura_documents
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- The history pull, back to the ring's first day: the earliest day saved so
-- far, and when it reached the start.
alter table public.oura_connection
  add column history_from date,
  add column history_done_at timestamptz;

-- Oura's own workout id, so a workout edited in Oura is replaced, not doubled.
alter table public.runs add column oura_id text;
alter table public.workouts add column oura_id text;

-- Workouts: when each set was ticked, when a session started and ended, and
-- the plan it followed (target sets and rep ranges at the time). -----------
alter table public.sets add column done_at timestamptz;

alter table public.workout_sessions
  add column started_at timestamptz,
  add column finished_at timestamptz,
  add column plan jsonb;

-- Every change to targets and profile, with its time (written by triggers,
-- so a change from any screen is kept). ------------------------------------
create table public.nutrition_targets_history (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users (id) on delete cascade,
  changed_at  timestamptz not null default now(),
  data        jsonb not null
);

create table public.profile_history (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users (id) on delete cascade,
  changed_at  timestamptz not null default now(),
  data        jsonb not null
);

alter table public.nutrition_targets_history enable row level security;
alter table public.profile_history enable row level security;

create policy "own rows" on public.nutrition_targets_history
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.profile_history
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Security invoker: the history row is written as you, so RLS applies.
create function public.keep_history()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if tg_op = 'UPDATE' and to_jsonb(new) - 'updated_at' = to_jsonb(old) - 'updated_at' then
    return new;
  end if;
  if tg_table_name = 'nutrition_targets' then
    insert into nutrition_targets_history (user_id, data) values (new.user_id, to_jsonb(new));
  else
    insert into profile_history (user_id, data) values (new.user_id, to_jsonb(new));
  end if;
  return new;
end;
$$;

create trigger nutrition_targets_history
  after insert or update on public.nutrition_targets
  for each row execute function public.keep_history();

create trigger profile_history
  after insert or update on public.profile
  for each row execute function public.keep_history();

-- Today's values, so the history starts from what you have now.
insert into public.nutrition_targets_history (user_id, changed_at, data)
select user_id, updated_at, to_jsonb(t) from public.nutrition_targets t;
insert into public.profile_history (user_id, changed_at, data)
select user_id, updated_at, to_jsonb(p) from public.profile p;

-- The calorie goal you saw, one row per food day (your Q3). -----------------
create table public.daily_goals (
  user_id          uuid not null default auth.uid()
                     references auth.users (id) on delete cascade,
  day              date not null,
  kind             text not null check (kind in ('maintenance', 'fixed')),
  total_kcal       int not null,
  baseline_kcal    int not null,
  resting_kcal     int,
  resting_from     text,        -- 'profile', 'oura' or 'watch'
  digestion_kcal   int,
  adjustment_kcal  int,
  activity_kcal    int not null,
  activity_source  text,        -- 'oura' or 'watch'; null without data
  deficit_kcal     int not null,
  protein_g        int,
  updated_at       timestamptz not null default now(),
  primary key (user_id, day)
);

alter table public.daily_goals enable row level security;

create policy "own rows" on public.daily_goals
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
