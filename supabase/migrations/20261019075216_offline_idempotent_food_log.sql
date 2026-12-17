-- Offline-friendly logging: a food entry may carry a client-generated id,
-- so replaying a queued log after reconnecting can never insert it twice.

drop function public.log_food_entry(date, text, uuid, timestamptz, jsonb);

create function public.log_food_entry(
  p_day date, p_name text, p_meal_id uuid, p_eaten_at timestamptz, p_items jsonb,
  p_id uuid default null
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id uuid := coalesce(p_id, gen_random_uuid());
begin
  insert into food_entries (id, day, name, meal_id, eaten_at)
  values (v_id, p_day, p_name, p_meal_id, p_eaten_at)
  on conflict (id) do nothing;
  if not found then
    return v_id; -- already logged (a retry)
  end if;

  perform write_food_entry_items(v_id, p_items);
  return v_id;
end;
$$;
