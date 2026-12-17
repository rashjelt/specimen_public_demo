-- Train: a template change never changes a past workout. A workout without
-- its own exercise list (exercise_ids null) follows its template, so right
-- before the template's exercises change (from a workout's "… and update
-- template", or Train → Edit), each such workout keeps the list it had.
-- Logged sets were never touched (they belong to the exercise, not the
-- template); this keeps the workouts' lists and order too. New workouts
-- still start from the template as it is then.
-- Security invoker, RLS applies (a user's own workouts only).
create function public.freeze_session_exercises()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  t uuid;
begin
  if tg_op = 'DELETE' then
    t := old.template_id;
  else
    t := new.template_id;
  end if;

  update workout_sessions s
     set exercise_ids = coalesce(
           (select array_agg(te.exercise_id order by te.position) from template_exercises te where te.template_id = t),
           '{}'
         )
   where s.template_id = t
     and s.exercise_ids is null;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

create trigger template_exercises_freeze_sessions
  before insert or update or delete on public.template_exercises
  for each row execute function public.freeze_session_exercises();
