-- How much of a set each muscle an exercise works indirectly gets
-- (2026-11-24, the user's request for finer hard sets): an object keyed by
-- muscle, e.g. {"Biceps": 0.75, "Forearms": 0.25}, each ¼, ½ or ¾, and
-- only for muscles in secondary_muscles. Null: the built-in list's shares
-- when the name is one of its exercises, else ½ each (worked out on the
-- phone, so a later change to the list reaches old exercises too). Set only
-- when the user changes a share in the app.

create or replace function public.exercise_shares_ok(p_shares jsonb, p_secondary text[])
returns boolean
language sql
immutable
set search_path = public
as $$
  select p_shares is null or (
    jsonb_typeof(p_shares) = 'object'
    and not exists (
      select 1 from jsonb_each(p_shares) e
      where jsonb_typeof(e.value) <> 'number'
         or (e.value #>> '{}')::numeric not in (0.25, 0.5, 0.75)
         or not (e.key = any (coalesce(p_secondary, '{}')))
    )
  )
$$;

alter table public.exercises
  add column secondary_shares jsonb,
  add constraint exercises_secondary_shares_ok check (public.exercise_shares_ok(secondary_shares, secondary_muscles));
