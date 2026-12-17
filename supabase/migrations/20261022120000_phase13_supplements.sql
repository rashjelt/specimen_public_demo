-- Phase 13a + 13b: supplements and medications (docs/phase-13-substances.md).
-- One category, 'supplement' (medicines included), on the generic intake
-- log, with a strength in mg, µg or g; anything with calories (fish oil)
-- is a food, typed per dose. AM and PM lists (intake_routine_items), and a
-- routine on each log so every checkmark knows its own entry. Logged food
-- items snapshot their food's substance, so an entry made only of drinks,
-- energy drinks or supplement foods isn't a meal.
-- Same single-user pattern: user_id defaults to auth.uid(), RLS per row.

-- The intake log: supplements, and strengths in µg and g. -------------------
alter table public.intake_products
  drop constraint intake_products_substance_check,
  add constraint intake_products_substance_check
    check (substance in ('caffeine', 'nicotine', 'supplement')),
  drop constraint intake_products_strength_unit_check,
  add constraint intake_products_strength_unit_check
    check (strength_unit in ('mg', 'mg/ml', '%', 'µg', 'g'));

alter table public.intake_entries
  drop constraint intake_entries_substance_check,
  add constraint intake_entries_substance_check
    check (substance in ('caffeine', 'nicotine', 'supplement')),
  -- The list it was ticked on; null = As needed (and caffeine, nicotine).
  add column routine text check (routine in ('am', 'pm'));

-- Supplements with calories are foods. -------------------------------------
alter table public.foods
  drop constraint foods_substance_check,
  add constraint foods_substance_check
    check (substance in ('alcohol', 'caffeine', 'supplement'));

-- A fish oil ticked on a list: null = an ordinary log.
alter table public.food_entries
  add column routine text check (routine in ('am', 'pm'));

-- Logged items snapshot the food's substance like its ABV: an entry made only
-- of drinks, caffeine foods or supplement foods isn't a meal.
alter table public.food_entry_items
  add column substance text;

update public.food_entry_items i
   set substance = f.substance
  from public.foods f
 where i.food_id = f.id
   and f.substance is not null;

create or replace function public.write_food_entry_items(p_entry_id uuid, p_items jsonb)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  delete from food_entry_items where entry_id = p_entry_id;

  insert into food_entry_items
    (entry_id, food_id, position, name, grams, unit,
     kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g, micros_100, abv, substance)
  select p_entry_id, f.id, (t.ord - 1)::int, f.name, (t.i ->> 'grams')::numeric, f.unit,
         f.kcal_100g, f.protein_100g, f.carbs_100g, f.fat_100g, f.fiber_100g, f.micros, f.abv, f.substance
  from jsonb_array_elements(p_items) with ordinality as t(i, ord)
  join foods f on f.id = (t.i ->> 'food_id')::uuid;

  update foods f
     set default_grams = (t.i ->> 'grams')::numeric
    from jsonb_array_elements(p_items) as t(i)
   where f.id = (t.i ->> 'food_id')::uuid;
end;
$$;

-- Logging takes the list it was ticked on (null for everything else).
drop function public.log_food_entry(date, text, uuid, timestamptz, jsonb, uuid);

create function public.log_food_entry(
  p_day date, p_name text, p_meal_id uuid, p_eaten_at timestamptz, p_items jsonb,
  p_id uuid default null, p_routine text default null
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id uuid := coalesce(p_id, gen_random_uuid());
begin
  insert into food_entries (id, day, name, meal_id, eaten_at, routine)
  values (v_id, p_day, p_name, p_meal_id, p_eaten_at, p_routine)
  on conflict (id) do nothing;
  if not found then
    return v_id; -- already logged (a retry)
  end if;

  perform write_food_entry_items(v_id, p_items);
  return v_id;
end;
$$;

-- AM and PM lists. ------------------------------------------------------------
-- Each item is a calorie-free supplement or a supplement food (fish oil).
-- Removing an item never touches what was logged.
create table public.intake_routine_items (
  id          uuid primary key default gen_random_uuid(),   -- the phone's id (offline replay)
  user_id     uuid not null default auth.uid()
                references auth.users (id) on delete cascade,
  routine     text not null check (routine in ('am', 'pm')),
  product_id  uuid references public.intake_products (id) on delete cascade,
  food_id     uuid references public.foods (id) on delete cascade,
  position    int not null default 0,
  created_at  timestamptz not null default now(),
  check (num_nonnulls(product_id, food_id) = 1),
  unique (user_id, routine, product_id),
  unique (user_id, routine, food_id)
);

create index intake_routine_items_user_idx on public.intake_routine_items (user_id, routine, position);

alter table public.intake_routine_items enable row level security;

create policy "own rows" on public.intake_routine_items
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Set one list as a whole, by the phone's ids (Edit, also replayed offline):
-- items left out are removed, the rest keep their order. Security invoker:
-- RLS applies.
create function public.set_routine_items(p_routine text, p_items jsonb)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  delete from intake_routine_items
   where routine = p_routine
     and id not in (select (t.i ->> 'id')::uuid from jsonb_array_elements(p_items) as t(i));

  insert into intake_routine_items (id, routine, product_id, food_id, position)
  select (t.i ->> 'id')::uuid, p_routine, (t.i ->> 'product_id')::uuid, (t.i ->> 'food_id')::uuid, (t.ord - 1)::int
  from jsonb_array_elements(p_items) with ordinality as t(i, ord)
  on conflict (id) do update set routine = excluded.routine, position = excluded.position;
end;
$$;
