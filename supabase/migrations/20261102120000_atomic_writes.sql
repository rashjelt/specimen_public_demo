-- Review 2026-11-02 (M4, M6, L6): writes that took several requests now
-- happen in one transaction each, so a failure half way leaves nothing
-- half saved, and the first-time seeds can't run twice at once. Every
-- function is security invoker: RLS applies, so it only touches your rows.

-- An ingredient, drink, caffeine food or supplement food, new or edited.
-- Only the label columns are taken from p_food (never id, user_id,
-- archived or deleted_at); keys left out keep their saved value. Label
-- corrections apply to everything logged of it (never the amounts). With
-- p_place, a food turned into a supplement goes on No list (you log it
-- through Food) and one turned back leaves every list.
create function public.save_food(p_id uuid, p_food jsonb, p_place boolean default false)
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
  v_new := jsonb_populate_record(v_old, p_food - 'id' - 'user_id' - 'created_at' - 'archived' - 'deleted_at');

  if v_old.id is null then
    insert into foods (id, name, unit, kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g,
                       default_grams, micros, substance, abv, serving, kcal_auto)
    values (coalesce(p_id, gen_random_uuid()), v_new.name, coalesce(v_new.unit, 'g'), v_new.kcal_100g,
            v_new.protein_100g, v_new.carbs_100g, v_new.fat_100g, v_new.fiber_100g, v_new.default_grams,
            coalesce(v_new.micros, '[]'::jsonb), v_new.substance, v_new.abv, v_new.serving,
            coalesce(v_new.kcal_auto, false))
    returning id into v_id;
  else
    v_id := v_old.id;
    update foods set
      name = v_new.name, unit = v_new.unit, kcal_100g = v_new.kcal_100g,
      protein_100g = v_new.protein_100g, carbs_100g = v_new.carbs_100g, fat_100g = v_new.fat_100g,
      fiber_100g = v_new.fiber_100g, default_grams = v_new.default_grams, micros = v_new.micros,
      substance = v_new.substance, abv = v_new.abv, serving = v_new.serving, kcal_auto = v_new.kcal_auto
     where id = v_id;
    update food_entry_items set
      name = v_new.name, unit = v_new.unit, kcal_100g = v_new.kcal_100g,
      protein_100g = v_new.protein_100g, carbs_100g = v_new.carbs_100g, fat_100g = v_new.fat_100g,
      fiber_100g = v_new.fiber_100g, micros_100 = v_new.micros, abv = v_new.abv, substance = v_new.substance
     where food_id = v_id;
  end if;

  v_was := coalesce(v_old.substance = 'supplement', false);
  v_now := coalesce(v_new.substance = 'supplement', false);
  if p_place and v_now and not v_was then
    insert into intake_routine_items (routine, food_id, position)
    select 'none', v_id, coalesce(max(position) + 1, 0) from intake_routine_items where routine = 'none'
    on conflict do nothing;
  elsif p_place and v_was and not v_now then
    delete from intake_routine_items where food_id = v_id;
  end if;
  return v_id;
end;
$$;

-- A calorie-free item (caffeine, nicotine, supplement), new or edited; its
-- logged entries take the new name, unit, content and strength, never a
-- new dose or time.
create function public.save_intake_product(
  p_id uuid, p_substance text, p_name text, p_unit text, p_default_dose numeric,
  p_content jsonb, p_strength numeric, p_strength_unit text
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  insert into intake_products (id, substance, name, unit, default_dose, content, strength, strength_unit)
  values (p_id, p_substance, p_name, p_unit, p_default_dose, p_content, p_strength, p_strength_unit)
  on conflict (id) do update set
    substance = excluded.substance, name = excluded.name, unit = excluded.unit,
    default_dose = excluded.default_dose, content = excluded.content,
    strength = excluded.strength, strength_unit = excluded.strength_unit;
  update intake_entries set
    name = p_name, unit = p_unit, content = p_content, strength = p_strength, strength_unit = p_strength_unit
   where product_id = p_id;
end;
$$;

-- Library → Delete: off every list and archived (the stamp trigger sets
-- deleted_at), in one go.
create function public.delete_substance(p_kind text, p_id uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  if p_kind = 'food' then
    delete from intake_routine_items where food_id = p_id;
    update foods set archived = true where id = p_id;
  elsif p_kind = 'product' then
    delete from intake_routine_items where product_id = p_id;
    update intake_products set archived = true where id = p_id;
  else
    raise exception 'Unknown kind %', p_kind using errcode = '22023';
  end if;
end;
$$;

-- Delete a night out: food logged after 04:00 goes back to the next day
-- (settled at the boundary), then the night goes. A night already gone
-- does nothing, so an offline replay is safe.
create function public.delete_night(p_id uuid, p_boundary timestamptz)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  if not exists (select 1 from nights where id = p_id) then
    return;
  end if;
  perform settle_night(p_id, p_boundary, 'manual', p_boundary);
  delete from nights where id = p_id;
end;
$$;

-- The "Full Body" template the first time Train opens. The lock makes two
-- tabs opening at once seed it once.
create function public.seed_full_body(p_name text, p_exercises jsonb)
returns boolean
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_template uuid;
begin
  perform pg_advisory_xact_lock(hashtext('seed_full_body'), hashtext(coalesce(auth.uid()::text, '')));
  if exists (select 1 from workout_templates) then
    return false;
  end if;
  insert into workout_templates (name) values (p_name) returning id into v_template;
  with ex as (
    select x.*, t.ord
      from jsonb_array_elements(p_exercises) with ordinality as t(e, ord),
           jsonb_to_record(t.e) as x(name text, muscle_group text, equipment text, is_dumbbell boolean,
                                     increment_kg numeric, target_sets int, rep_low int, rep_high int)
  ), made as (
    insert into exercises (name, muscle_group, equipment, is_dumbbell, increment_kg)
    select name, muscle_group, equipment, is_dumbbell, increment_kg from ex order by ord
    returning id, name
  )
  insert into template_exercises (template_id, exercise_id, position, target_sets, rep_low, rep_high)
  select v_template, made.id, (ex.ord - 1)::int, ex.target_sets, ex.rep_low, ex.rep_high
    from ex join made on made.name = ex.name;
  return true;
end;
$$;

-- Move an exercise one place up (-1) or down (+1) in its template: both
-- positions change together or not at all.
create function public.move_template_exercise(p_id uuid, p_dir int)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_me template_exercises;
  v_other template_exercises;
begin
  select * into v_me from template_exercises where id = p_id for update;
  if v_me.id is null then
    return;
  end if;
  if p_dir < 0 then
    select * into v_other from template_exercises
     where template_id = v_me.template_id and (position, id) < (v_me.position, v_me.id)
     order by position desc, id desc limit 1 for update;
  else
    select * into v_other from template_exercises
     where template_id = v_me.template_id and (position, id) > (v_me.position, v_me.id)
     order by position, id limit 1 for update;
  end if;
  if v_other.id is null then
    return;
  end if;
  update template_exercises set position = v_other.position where id = v_me.id;
  update template_exercises set position = v_me.position where id = v_other.id;
end;
$$;

-- A new exercise at the end of a template: the exercise and its place in
-- one go (no exercise left without a template row).
create function public.add_template_exercise(
  p_template_id uuid, p_name text, p_muscle_group text, p_secondary_muscles text[],
  p_equipment text, p_is_dumbbell boolean, p_increment_kg numeric,
  p_target_sets int, p_rep_low int, p_rep_high int
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_ex uuid;
begin
  perform 1 from workout_templates where id = p_template_id for update;
  if not found then
    raise exception 'Template not found' using errcode = '22023';
  end if;
  insert into exercises (name, muscle_group, secondary_muscles, equipment, is_dumbbell, increment_kg)
  values (p_name, p_muscle_group, p_secondary_muscles, p_equipment, p_is_dumbbell, p_increment_kg)
  returning id into v_ex;
  insert into template_exercises (template_id, exercise_id, position, target_sets, rep_low, rep_high)
  select p_template_id, v_ex, coalesce(max(position) + 1, 0), p_target_sets, p_rep_low, p_rep_high
    from template_exercises where template_id = p_template_id;
  return v_ex;
end;
$$;

-- Your Substances presets, the first time the tab opens: only when there's
-- no drink, caffeine food or intake item yet (hidden ones count). Locked,
-- so two screens opening at once seed once (L6).
create function public.seed_substances(p_foods jsonb, p_products jsonb)
returns boolean
language plpgsql
security invoker
set search_path = public
as $$
begin
  perform pg_advisory_xact_lock(hashtext('seed_substances'), hashtext(coalesce(auth.uid()::text, '')));
  if exists (select 1 from foods where substance is not null) or exists (select 1 from intake_products) then
    return false;
  end if;
  insert into foods (name, unit, kcal_100g, protein_100g, carbs_100g, fat_100g, micros,
                     substance, abv, serving, default_grams, kcal_auto)
  select x.name, x.unit, x.kcal_100g, x.protein_100g, x.carbs_100g, x.fat_100g, x.micros,
         x.substance, x.abv, x.serving, x.serving, x.kcal_auto
    from jsonb_to_recordset(p_foods) as x(name text, unit text, kcal_100g numeric, protein_100g numeric,
      carbs_100g numeric, fat_100g numeric, micros jsonb, substance text, abv numeric, serving numeric,
      kcal_auto boolean);
  insert into intake_products (substance, name, unit, default_dose, content, strength, strength_unit, position)
  select x.substance, x.name, x.unit, x.default_dose, x.content, x.strength, x.strength_unit, (t.ord - 1)::int
    from jsonb_array_elements(p_products) with ordinality as t(p, ord),
         jsonb_to_record(t.p) as x(substance text, name text, unit text, default_dose numeric, content jsonb,
                                   strength numeric, strength_unit text);
  return true;
end;
$$;

-- The supplement defaults (Vitamin D on AM, Magnesium on PM), the first
-- time the lists open: only when no supplement and no list item exists yet.
create function public.seed_supplements(p_products jsonb)
returns boolean
language plpgsql
security invoker
set search_path = public
as $$
begin
  perform pg_advisory_xact_lock(hashtext('seed_supplements'), hashtext(coalesce(auth.uid()::text, '')));
  if exists (select 1 from intake_products where substance = 'supplement')
     or exists (select 1 from foods where substance = 'supplement')
     or exists (select 1 from intake_routine_items) then
    return false;
  end if;
  with made as (
    insert into intake_products (substance, name, unit, default_dose, content, position)
    select 'supplement', x.name, x.unit, 1, '[]'::jsonb, (t.ord - 1)::int
      from jsonb_array_elements(p_products) with ordinality as t(p, ord),
           jsonb_to_record(t.p) as x(name text, unit text, routine text)
    returning id, name
  )
  insert into intake_routine_items (routine, product_id, position)
  select x.routine, made.id, 0
    from jsonb_to_recordset(p_products) as x(name text, unit text, routine text)
    join made on made.name = x.name;
  return true;
end;
$$;

-- A logged meal whose food can't be read (deleted, or not yours) used to
-- lose that item without a word; now the whole log is refused and the
-- phone says it wasn't saved.
create or replace function public.write_food_entry_items(p_entry_id uuid, p_items jsonb)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_n int;
begin
  delete from food_entry_items where entry_id = p_entry_id;

  insert into food_entry_items
    (entry_id, food_id, position, name, grams, unit,
     kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g, micros_100, abv, substance)
  select p_entry_id, f.id, (t.ord - 1)::int, f.name, (t.i ->> 'grams')::numeric, f.unit,
         f.kcal_100g, f.protein_100g, f.carbs_100g, f.fat_100g, f.fiber_100g, f.micros, f.abv, f.substance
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
