-- Fasting days (2026-11-08): a food day with 0–50 kcal is unlogged unless
-- you say you fasted. Today asks the morning after; Food's day view can set
-- or clear it for any day. 'fasted' counts the day as logged with what it
-- has (0 kcal is real data for averages, the streak and maintenance);
-- 'not_logged' keeps it unlogged and stops the question. One row per day.
create table public.food_day_marks (
  user_id     uuid not null default auth.uid()
                references auth.users (id) on delete cascade,
  day         date not null,
  status      text not null check (status in ('fasted', 'not_logged')),
  updated_at  timestamptz not null default now(),
  primary key (user_id, day)
);

alter table public.food_day_marks enable row level security;

create policy "own rows" on public.food_day_marks
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
