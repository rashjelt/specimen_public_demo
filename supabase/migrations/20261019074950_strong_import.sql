-- Phase 7: import past workouts (Strong CSV) in batches, atomically.
-- p_sessions: [{"performed_at": iso, "notes": text|null,
--               "sets": [{"exercise_id", "position", "reps", "weight_kg", "is_warmup", "rir"}]}]
-- Sessions whose start time already exists are skipped, so re-importing the
-- same file is harmless. Returns the number of sessions inserted.
-- security invoker → RLS applies (own rows, own exercises only).

create function public.import_sessions(p_sessions jsonb)
returns int
language plpgsql
security invoker
set search_path = public
as $$
declare
  s jsonb;
  v_id uuid;
  v_count int := 0;
begin
  for s in select * from jsonb_array_elements(p_sessions) loop
    if exists (
      select 1 from workout_sessions where performed_at = (s ->> 'performed_at')::timestamptz
    ) then
      continue;
    end if;
    -- Skip sessions with no set on one of this user's exercises (no empty sessions).
    if not exists (
      select 1 from jsonb_array_elements(s -> 'sets') as x
      join exercises e on e.id = (x ->> 'exercise_id')::uuid
    ) then
      continue;
    end if;

    insert into workout_sessions (performed_at, notes)
    values ((s ->> 'performed_at')::timestamptz, nullif(s ->> 'notes', ''))
    returning id into v_id;

    insert into sets (session_id, exercise_id, position, reps, weight_kg, is_warmup, rir)
    select v_id,
           (x ->> 'exercise_id')::uuid,
           (x ->> 'position')::int,
           (x ->> 'reps')::int,
           (x ->> 'weight_kg')::numeric,
           coalesce((x ->> 'is_warmup')::boolean, false),
           (x ->> 'rir')::int
    from jsonb_array_elements(s -> 'sets') as x
    join exercises e on e.id = (x ->> 'exercise_id')::uuid;

    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;
