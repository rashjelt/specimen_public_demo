-- Food plan step 2c (2026-11-13): a mixed food's recipe. keho's mix screen
-- saves the ingredients with the food: each Fineli food's ID and its grams
-- per 100 g of product exactly as confirmed, and whether the number was
-- typed: [{"fineli": "110", "grams": 45.2, "typed": false}, ...]. Null for
-- a food that isn't a mix.
--
-- save_food takes `recipe` from p_food like any label key: a key left out
-- keeps the saved value (jsonb_populate_record over the old row), so the
-- frozen web's food form, which never sends it, leaves a recipe alone.
-- foods_history keeps the old recipe with each replaced version (to_jsonb).

alter table public.foods add column recipe jsonb;

alter table public.foods add constraint foods_recipe_list
  check (recipe is null or (jsonb_typeof(recipe) = 'array' and jsonb_array_length(recipe) <= 100));

create or replace function public.save_food(
  p_id uuid, p_food jsonb, p_place boolean default false, p_routine_item_id uuid default null,
  p_fix_past boolean default true
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_old foods;
  v_new foods;
  v_id uuid;
  v_was boolean;
  v_now boolean;
begin
  if p_id is not null then
    select * into v_old from foods where id = p_id for update;
  end if;
  v_new := jsonb_populate_record(v_old, p_food - 'id' - 'user_id' - 'created_at' - 'archived' - 'deleted_at'
                                        - 'updated_at' - 'change_xid');

  if v_old.id is null then
    insert into foods (id, name, unit, kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g,
                       default_grams, micros, substance, abv, serving, kcal_auto, recipe)
    values (coalesce(p_id, gen_random_uuid()), v_new.name, coalesce(v_new.unit, 'g'), v_new.kcal_100g,
            v_new.protein_100g, v_new.carbs_100g, v_new.fat_100g, v_new.fiber_100g, v_new.default_grams,
            coalesce(v_new.micros, '[]'::jsonb), v_new.substance, v_new.abv, v_new.serving,
            coalesce(v_new.kcal_auto, false), v_new.recipe)
    returning id into v_id;
  else
    v_id := v_old.id;
    update foods set
      name = v_new.name, unit = v_new.unit, kcal_100g = v_new.kcal_100g,
      protein_100g = v_new.protein_100g, carbs_100g = v_new.carbs_100g, fat_100g = v_new.fat_100g,
      fiber_100g = v_new.fiber_100g, default_grams = v_new.default_grams, micros = v_new.micros,
      substance = v_new.substance, abv = v_new.abv, serving = v_new.serving, kcal_auto = v_new.kcal_auto,
      recipe = v_new.recipe
     where id = v_id;
    if coalesce(p_fix_past, true) then
      update food_entry_items set
        name = v_new.name, unit = v_new.unit, kcal_100g = v_new.kcal_100g,
        protein_100g = v_new.protein_100g, carbs_100g = v_new.carbs_100g, fat_100g = v_new.fat_100g,
        fiber_100g = v_new.fiber_100g, micros_100 = v_new.micros, abv = v_new.abv, substance = v_new.substance
       where food_id = v_id;
    end if;
  end if;

  v_was := coalesce(v_old.substance = 'supplement', false);
  v_now := coalesce(v_new.substance = 'supplement', false);
  if p_place and v_now and not v_was then
    insert into intake_routine_items (id, routine, food_id, position)
    select coalesce(p_routine_item_id, gen_random_uuid()), 'none', v_id, coalesce(max(position) + 1, 0)
      from intake_routine_items where routine = 'none'
    on conflict do nothing;
  elsif p_place and v_was and not v_now then
    delete from intake_routine_items where food_id = v_id;
  end if;
  return v_id;
end;
$$;
