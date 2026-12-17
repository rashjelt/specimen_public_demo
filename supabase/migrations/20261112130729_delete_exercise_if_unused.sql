-- The exercise list (keho, docs/train-templates-plan.md → Step 2): deleting
-- an exercise from its page. A plain delete would take the exercise's sets
-- with it (sets.exercise_id is on delete cascade), so this deletes only an
-- exercise with no logged sets and refuses one with sets (the phone shows
-- the refusal on its failed list). Its template rows go by the cascade,
-- which freezes each following workout's exercise list first
-- (freeze_session_exercises). One already gone does nothing, so an offline
-- replay is safe. No table change.
create function public.delete_exercise_if_unused(p_id uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  if exists (select 1 from sets where exercise_id = p_id) then
    raise exception 'This exercise has logged sets, so it stays' using errcode = '22023';
  end if;
  delete from exercises where id = p_id;
end;
$$;
