-- Food: brand and Finnish/English food names (2026-11-16). A food has its
-- Finnish name (`name`, as before), its English name (`name_en`) and its
-- brand (`brand`); keho shows the name in the language chosen in Settings
-- with the brand in parentheses. Both are nullable: every food so far has
-- neither, and the web never sends them.
--
-- A logged item snapshots both, the same way it snapshots `name`: a past log
-- keeps the names it was logged with (save_food with p_fix_past false), and
-- editing a logged meal keeps an item's snapshot while its food stays.
--
-- save_food takes both from p_food like any label key: a key left out keeps
-- the saved value (jsonb_populate_record over the old row), so the frozen
-- web's food form, which never sends them, leaves them alone.

alter table public.foods add column name_en text;
alter table public.foods add column brand text;
alter table public.food_entry_items add column name_en text;
alter table public.food_entry_items add column brand text;

alter table public.foods add constraint foods_name_en_length
  check (name_en is null or char_length(name_en) between 1 and 120);
alter table public.foods add constraint foods_brand_length
  check (brand is null or char_length(brand) between 1 and 80);

-- save_food -------------------------------------------------------------------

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
                       default_grams, micros, substance, abv, serving, kcal_auto, recipe, barcode, catalog_source,
                       name_en, brand)
    values (coalesce(p_id, gen_random_uuid()), v_new.name, coalesce(v_new.unit, 'g'), v_new.kcal_100g,
            v_new.protein_100g, v_new.carbs_100g, v_new.fat_100g, v_new.fiber_100g, v_new.default_grams,
            coalesce(v_new.micros, '[]'::jsonb), v_new.substance, v_new.abv, v_new.serving,
            coalesce(v_new.kcal_auto, false), v_new.recipe, v_new.barcode, v_new.catalog_source,
            v_new.name_en, v_new.brand)
    returning id into v_id;
  else
    v_id := v_old.id;
    update foods set
      name = v_new.name, unit = v_new.unit, kcal_100g = v_new.kcal_100g,
      protein_100g = v_new.protein_100g, carbs_100g = v_new.carbs_100g, fat_100g = v_new.fat_100g,
      fiber_100g = v_new.fiber_100g, default_grams = v_new.default_grams, micros = v_new.micros,
      substance = v_new.substance, abv = v_new.abv, serving = v_new.serving, kcal_auto = v_new.kcal_auto,
      recipe = v_new.recipe, barcode = v_new.barcode, catalog_source = v_new.catalog_source,
      name_en = v_new.name_en, brand = v_new.brand
     where id = v_id;
    if coalesce(p_fix_past, true) then
      update food_entry_items set
        name = v_new.name, unit = v_new.unit, kcal_100g = v_new.kcal_100g,
        protein_100g = v_new.protein_100g, carbs_100g = v_new.carbs_100g, fat_100g = v_new.fat_100g,
        fiber_100g = v_new.fiber_100g, micros_100 = v_new.micros, abv = v_new.abv, substance = v_new.substance,
        name_en = v_new.name_en, brand = v_new.brand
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

-- write_food_entry_items (log_food_entry, update_food_entry): the names too ---

create or replace function public.write_food_entry_items(p_entry_id uuid, p_items jsonb)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_n int;
  v_kept jsonb;
  v_ids uuid[];
begin
  -- The label (and serving) this entry's items were logged with, per food.
  select jsonb_object_agg(food_id::text, to_jsonb(i)) into v_kept
    from food_entry_items i
   where entry_id = p_entry_id and food_id is not null;

  v_ids := array(select child_id(t.i) from jsonb_array_elements(p_items) as t(i) where child_id(t.i) is not null);
  if cardinality(v_ids) > 0 then
    delete from food_entry_items where entry_id = p_entry_id and id <> all (v_ids);
  else
    delete from food_entry_items where entry_id = p_entry_id;
  end if;

  insert into food_entry_items
    (id, entry_id, food_id, position, name, grams, unit,
     kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g, micros_100, abv, substance, serving,
     name_en, brand)
  select coalesce(child_id(t.i), gen_random_uuid()), p_entry_id, f.id, (t.ord - 1)::int,
         case when k.id is null then f.name else k.name end,
         (t.i ->> 'grams')::numeric,
         case when k.id is null then f.unit else k.unit end,
         case when k.id is null then f.kcal_100g else k.kcal_100g end,
         case when k.id is null then f.protein_100g else k.protein_100g end,
         case when k.id is null then f.carbs_100g else k.carbs_100g end,
         case when k.id is null then f.fat_100g else k.fat_100g end,
         case when k.id is null then f.fiber_100g else k.fiber_100g end,
         case when k.id is null then f.micros else k.micros_100 end,
         case when k.id is null then f.abv else k.abv end,
         case when k.id is null then f.substance else k.substance end,
         coalesce(k.serving, f.serving),
         case when k.id is null then f.name_en else k.name_en end,
         case when k.id is null then f.brand else k.brand end
  from jsonb_array_elements(p_items) with ordinality as t(i, ord)
  join foods f on f.id = (t.i ->> 'food_id')::uuid
  left join lateral jsonb_populate_record(null::food_entry_items, v_kept -> f.id::text) as k on true
  on conflict (id) do update set
    entry_id = excluded.entry_id, food_id = excluded.food_id, position = excluded.position,
    name = excluded.name, grams = excluded.grams, unit = excluded.unit,
    kcal_100g = excluded.kcal_100g, protein_100g = excluded.protein_100g, carbs_100g = excluded.carbs_100g,
    fat_100g = excluded.fat_100g, fiber_100g = excluded.fiber_100g, micros_100 = excluded.micros_100,
    abv = excluded.abv, substance = excluded.substance, serving = excluded.serving,
    name_en = excluded.name_en, brand = excluded.brand;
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
