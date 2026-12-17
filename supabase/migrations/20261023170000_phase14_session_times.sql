-- Phase 14: saving a session keeps when each set was ticked (✓), the
-- session's start (first ✓) and end (Done, else the last ✓), and on the
-- first save the plan it followed (the template's target sets and rep
-- ranges then), so later template edits don't rewrite it. Same atomic
-- replace as before; security invoker, RLS applies.

drop function public.save_session_sets(uuid, jsonb);

create function public.save_session_sets(p_session_id uuid, p_sets jsonb, p_finished_at timestamptz default null)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  -- Lock the session so two saves of it (e.g. an outbox replay and a tap)
  -- run one after the other instead of interleaving.
  perform 1 from workout_sessions where id = p_session_id for update;
  if not found and jsonb_array_length(p_sets) > 0 then
    raise exception 'Session not found' using errcode = 'P0002';
  end if;

  delete from sets where session_id = p_session_id;

  insert into sets (session_id, exercise_id, position, reps, weight_kg, is_warmup, rir, done_at)
  select p_session_id,
         (x ->> 'exercise_id')::uuid,
         coalesce((x ->> 'position')::int, 0),
         (x ->> 'reps')::int,
         (x ->> 'weight_kg')::numeric,
         coalesce((x ->> 'is_warmup')::boolean, false),
         (x ->> 'rir')::int,
         (x ->> 'done_at')::timestamptz
  from jsonb_array_elements(p_sets) as x;

  update workout_sessions s
     set started_at = coalesce(
           (select min(done_at) from sets where session_id = p_session_id),
           s.started_at),
         finished_at = coalesce(
           p_finished_at,
           greatest(s.finished_at, (select max(done_at) from sets where session_id = p_session_id))),
         plan = coalesce(s.plan, (
           select jsonb_agg(jsonb_build_object(
                    'exercise_id', te.exercise_id, 'position', te.position,
                    'target_sets', te.target_sets, 'rep_low', te.rep_low, 'rep_high', te.rep_high)
                  order by te.position)
             from template_exercises te
            where te.template_id = s.template_id))
   where s.id = p_session_id;
end;
$$;
