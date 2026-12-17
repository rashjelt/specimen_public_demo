-- Drinks counted by servings, and alcohol logged on Substances (2026-11-08).
--
-- 1. Each logged item keeps the drink's serving size (ml) as it was when
--    logged, so 300 ml of a 150 ml wine counts as 2 drinks and a later
--    change to the serving size never recounts past nights. Unlike the
--    label values (ABV, kcal …), save_food doesn't refresh it. Rewriting an
--    entry's items (update_food_entry) keeps each food's earlier snapshot.
--    Backfilled for drinks already logged, from each drink's current
--    serving size.
-- 2. Settings → Substances → Log alcohol: Food (default) or Substances.
--    The profile_history trigger keeps its changes.

alter table public.food_entry_items
  add column serving numeric(6, 1) check (serving > 0);

update public.food_entry_items i
   set serving = f.serving
  from public.foods f
 where i.food_id = f.id
   and i.abv is not null
   and f.serving is not null;

alter table public.profile
  add column alcohol_on_substances boolean not null default false;

create or replace function public.write_food_entry_items(p_entry_id uuid, p_items jsonb)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_n int;
  v_kept jsonb;
begin
  -- The serving sizes this entry was logged with, per food (kept on a rewrite).
  select jsonb_object_agg(food_id::text, serving) into v_kept
    from food_entry_items
   where entry_id = p_entry_id and food_id is not null and serving is not null;

  delete from food_entry_items where entry_id = p_entry_id;

  insert into food_entry_items
    (entry_id, food_id, position, name, grams, unit,
     kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g, micros_100, abv, substance, serving)
  select p_entry_id, f.id, (t.ord - 1)::int, f.name, (t.i ->> 'grams')::numeric, f.unit,
         f.kcal_100g, f.protein_100g, f.carbs_100g, f.fat_100g, f.fiber_100g, f.micros, f.abv, f.substance,
         coalesce((v_kept ->> f.id::text)::numeric, f.serving)
  from jsonb_array_elements(p_items) with ordinality as t(i, ord)
  join foods f on f.id = (t.i ->> 'food_id')::uuid;
  get diagnostics v_n = row_count;
  if v_n <> jsonb_array_length(p_items) then
    raise exception 'A food in this meal no longer exists' using errcode = '23503';
  end if;

  update foods f
     set default_grams = (t.i ->> 'grams')::numeric
    from jsonb_array_elements(p_items) as t(i)
   where f.id = (t.i ->> 'food_id')::uuid;
end;
$$;
