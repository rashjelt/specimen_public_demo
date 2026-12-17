-- Batch E2 (2026-11-11): a log's created_at is when it was logged on the
-- phone, not when the server received it. A log queued offline and sent
-- hours later kept the send time. The phone sends its moment: as
-- p_created_at here (a meal or a drink), and as created_at in the row it
-- inserts for an intake, a skip and a weigh-in. Nothing reads created_at
-- as the server's time: it orders rows, the export and the declined meal
-- suggestions' window. Left out (the web, an older queued log): now().

drop function public.log_food_entry(date, text, uuid, timestamptz, jsonb, uuid, text);

create function public.log_food_entry(
  p_day date, p_name text, p_meal_id uuid, p_eaten_at timestamptz, p_items jsonb,
  p_id uuid default null, p_routine text default null, p_created_at timestamptz default null
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id uuid := coalesce(p_id, gen_random_uuid());
begin
  insert into food_entries (id, day, name, meal_id, eaten_at, routine, created_at)
  values (v_id, p_day, p_name, p_meal_id, p_eaten_at, p_routine, coalesce(p_created_at, now()))
  on conflict (id) do nothing;
  if not found then
    return v_id; -- already logged (a retry)
  end if;

  perform write_food_entry_items(v_id, p_items);
  return v_id;
end;
$$;
