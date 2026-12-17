-- Phase 1: workout logging.
-- Single user: every table is RLS-restricted to auth.uid(), and user_id
-- defaults to auth.uid() so client inserts never need to pass it.

create extension if not exists pgcrypto;

-- Exercises -----------------------------------------------------------------
create table public.exercises (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid()
                  references auth.users (id) on delete cascade,
  name          text not null,
  muscle_group  text not null,
  equipment     text not null,              -- 'Dumbbell' | 'Machine' | 'Cable' | …
  is_dumbbell   boolean not null default false,
  increment_kg  numeric not null default 2.5,
  created_at    timestamptz not null default now()
);

-- Templates -----------------------------------------------------------------
create table public.workout_templates (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid()
                references auth.users (id) on delete cascade,
  name        text not null,
  created_at  timestamptz not null default now()
);

create table public.template_exercises (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid()
                 references auth.users (id) on delete cascade,
  template_id  uuid not null references public.workout_templates (id) on delete cascade,
  exercise_id  uuid not null references public.exercises (id) on delete cascade,
  position     int not null default 0,
  target_sets  int not null default 3,
  rep_low      int not null default 8,
  rep_high     int not null default 12
);

-- Sessions & sets -----------------------------------------------------------
create table public.workout_sessions (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid()
                  references auth.users (id) on delete cascade,
  template_id   uuid references public.workout_templates (id) on delete set null,
  performed_at  timestamptz not null default now(),
  notes         text,
  created_at    timestamptz not null default now()
);

create table public.sets (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid()
                references auth.users (id) on delete cascade,
  session_id  uuid not null references public.workout_sessions (id) on delete cascade,
  exercise_id uuid not null references public.exercises (id) on delete cascade,
  position    int not null default 0,
  reps        int not null check (reps >= 0),
  weight_kg   numeric not null check (weight_kg >= 0),
  is_warmup   boolean not null default false,
  rir         int check (rir between 0 and 4),
  created_at  timestamptz not null default now()
);

-- Indexes for the common access paths.
create index template_exercises_template_idx on public.template_exercises (template_id, position);
create index workout_sessions_user_time_idx on public.workout_sessions (user_id, performed_at desc);
create index sets_session_idx on public.sets (session_id, position);
create index sets_exercise_idx on public.sets (exercise_id);

-- Row Level Security: each row belongs to one user. -------------------------
alter table public.exercises          enable row level security;
alter table public.workout_templates  enable row level security;
alter table public.template_exercises enable row level security;
alter table public.workout_sessions   enable row level security;
alter table public.sets               enable row level security;

create policy "own rows" on public.exercises
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.workout_templates
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.template_exercises
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.workout_sessions
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.sets
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
