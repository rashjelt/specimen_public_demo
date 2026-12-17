-- Food: per-100 ml liquids and optional micronutrients.
-- `grams` columns now mean "amount in the food's unit" (g or ml).
-- micros = [{"key","name","unit","amount"}] per 100 g / 100 ml, in the
-- catalogue unit (lib/metrics/micros.ts). Logged items snapshot both.

alter table public.foods
  add column unit   text  not null default 'g' check (unit in ('g', 'ml')),
  add column micros jsonb not null default '[]'::jsonb;

alter table public.food_entry_items
  add column unit       text  not null default 'g' check (unit in ('g', 'ml')),
  add column micros_100 jsonb not null default '[]'::jsonb;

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
     kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g, micros_100)
  select p_entry_id, f.id, (t.ord - 1)::int, f.name, (t.i ->> 'grams')::numeric, f.unit,
         f.kcal_100g, f.protein_100g, f.carbs_100g, f.fat_100g, f.fiber_100g, f.micros
  from jsonb_array_elements(p_items) with ordinality as t(i, ord)
  join foods f on f.id = (t.i ->> 'food_id')::uuid;

  update foods f
     set default_grams = (t.i ->> 'grams')::numeric
    from jsonb_array_elements(p_items) as t(i)
   where f.id = (t.i ->> 'food_id')::uuid;
end;
$$;
