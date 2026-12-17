-- Train: changing or adding an exercise during a workout can also change
-- the template ("Also change the template", off by default). One call per
-- change, by exercise ids, so a replay from the outbox changes nothing:
--   from + to: the template's `from` becomes `to` in its place (sets and
--              reps kept); `to` already on it: `from` just goes;
--   to only:   `to` at the end (3 sets of 8–12), once;
--   from only: `from` off the template.
-- Security invoker, RLS applies.
create function public.change_template_exercise(p_template_id uuid, p_from uuid, p_to uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  perform 1 from workout_templates where id = p_template_id for update;
  if not found then
    raise exception 'Template not found' using errcode = '22023';
  end if;

  if p_to is not null and exists (select 1 from template_exercises where template_id = p_template_id and exercise_id = p_to) then
    if p_from is not null and p_from <> p_to then
      delete from template_exercises where template_id = p_template_id and exercise_id = p_from;
    end if;
    return;
  end if;

  if p_from is not null and p_to is not null then
    update template_exercises set exercise_id = p_to where template_id = p_template_id and exercise_id = p_from;
    if found then
      return;
    end if;
  end if;

  if p_to is not null then
    insert into template_exercises (template_id, exercise_id, position, target_sets, rep_low, rep_high)
    select p_template_id, p_to, coalesce(max(position) + 1, 0), 3, 8, 12
      from template_exercises where template_id = p_template_id;
  elsif p_from is not null then
    delete from template_exercises where template_id = p_template_id and exercise_id = p_from;
  end if;
end;
$$;
