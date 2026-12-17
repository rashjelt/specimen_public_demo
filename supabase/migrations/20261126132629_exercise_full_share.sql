-- A full set for more than one muscle (2026-11-26, the user's answer 4a in
-- docs/workout-polish-plan.md): a muscle in secondary_muscles may now have a
-- share of 1, a whole set like the main muscle's (walking lunges: Quads and
-- Glutes 1 each). The shares ¼, ½ and ¾ stay; anything else is still
-- refused. The check constraint calls this function, so replacing it is the
-- whole change; it only widens, so every stored row still passes.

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
         or (e.value #>> '{}')::numeric not in (0.25, 0.5, 0.75, 1)
         or not (e.key = any (coalesce(p_secondary, '{}')))
    )
  )
$$;
