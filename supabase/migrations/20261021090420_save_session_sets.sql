-- Phase 11: save a workout session's sets atomically. The app replaced a
-- session's sets with two requests (delete, then insert), so a failed
-- insert (e.g. RIR 5 breaking the check) left the session with no sets.
-- Here both run in one transaction: any error rolls the delete back.
-- p_sets: [{"exercise_id", "position", "reps", "weight_kg", "is_warmup", "rir"}]
-- security invoker → RLS applies: only your own sets are deleted, and sets
-- can only be saved into a session you can see (your own).

create function public.save_session_sets(p_session_id uuid, p_sets jsonb)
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

  insert into sets (session_id, exercise_id, position, reps, weight_kg, is_warmup, rir)
  select p_session_id,
         (x ->> 'exercise_id')::uuid,
         coalesce((x ->> 'position')::int, 0),
         (x ->> 'reps')::int,
         (x ->> 'weight_kg')::numeric,
         coalesce((x ->> 'is_warmup')::boolean, false),
         (x ->> 'rir')::int
  from jsonb_array_elements(p_sets) as x;
end;
$$;
