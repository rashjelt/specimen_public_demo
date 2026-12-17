-- Batch E1 (2026-11-11): editing a food's label or an intake product's
-- strength rewrote every past log of it, and the old values were gone.
--
-- 1. Every earlier version of a food and of an intake product is kept, out
--    of sight: foods_history and intake_products_history, one row per
--    replaced version (the old row as jsonb) with when it was replaced.
--    Written by triggers, so an edit from any path is kept. Bookkeeping
--    columns don't make a version: default_grams (follows every log),
--    archived, deleted_at, position, updated_at, change_xid. Server only:
--    no change tracking, not synced to the phone. No foreign key to the
--    item, so a purged item's versions stay. Readable and appendable by
--    their owner, never changed.
-- 2. save_food and save_intake_product take p_fix_past (default true, the
--    web's behaviour so far). False: past logs keep their snapshot (every
--    copied value, name included) and only new logs take the new values.
-- 3. write_food_entry_items (editing a logged meal) keeps the label
--    snapshot an item was logged with when its food stays the same, so a
--    log kept by "Only new logs" doesn't take the new label when its amount
--    is edited later. Before, a re-snapshot equalled the old one anyway,
--    since save_food always rewrote every log.

-- Versions --------------------------------------------------------------------

create table public.foods_history (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users (id) on delete cascade,
  food_id      uuid not null,         -- no foreign key: kept after a purge
  replaced_at  timestamptz not null default now(),
  data         jsonb not null         -- the version replaced, as it was saved
);

create table public.intake_products_history (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references auth.users (id) on delete cascade,
  product_id   uuid not null,         -- no foreign key: kept after a purge
  replaced_at  timestamptz not null default now(),
  data         jsonb not null
);

create index foods_history_food_idx on public.foods_history (user_id, food_id, replaced_at);
create index intake_products_history_product_idx on public.intake_products_history (user_id, product_id, replaced_at);

alter table public.foods_history enable row level security;
alter table public.intake_products_history enable row level security;

create policy "own rows" on public.foods_history
  for select using (user_id = auth.uid());
create policy "own rows added" on public.foods_history
  for insert with check (user_id = auth.uid());
create policy "own rows" on public.intake_products_history
  for select using (user_id = auth.uid());
create policy "own rows added" on public.intake_products_history
  for insert with check (user_id = auth.uid());

-- Security invoker, like keep_history: the version is written as you.
create function public.keep_version()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_old jsonb := to_jsonb(old) - 'default_grams' - 'archived' - 'deleted_at' - 'position' - 'updated_at' - 'change_xid';
  v_new jsonb := to_jsonb(new) - 'default_grams' - 'archived' - 'deleted_at' - 'position' - 'updated_at' - 'change_xid';
begin
  if v_old = v_new then
    return new;
  end if;
  if tg_table_name = 'foods' then
    insert into foods_history (user_id, food_id, data) values (old.user_id, old.id, to_jsonb(old) - 'change_xid');
  else
    insert into intake_products_history (user_id, product_id, data) values (old.user_id, old.id, to_jsonb(old) - 'change_xid');
  end if;
  return new;
end;
$$;

create trigger foods_history
  after update on public.foods
  for each row execute function public.keep_version();

create trigger intake_products_history
  after update on public.intake_products
  for each row execute function public.keep_version();

-- save_food -------------------------------------------------------------------

drop function public.save_food(uuid, jsonb, boolean, uuid);

create function public.save_food(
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

-- save_intake_product ---------------------------------------------------------

drop function public.save_intake_product(uuid, text, text, text, numeric, jsonb, numeric, text);

create function public.save_intake_product(
  p_id uuid, p_substance text, p_name text, p_unit text, p_default_dose numeric,
  p_content jsonb, p_strength numeric, p_strength_unit text, p_fix_past boolean default true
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
  if coalesce(p_fix_past, true) then
    update intake_entries set
      name = p_name, unit = p_unit, content = p_content, strength = p_strength, strength_unit = p_strength_unit
     where product_id = p_id;
  end if;
end;
$$;

-- write_food_entry_items: an item of the same food keeps its snapshot ---------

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
     kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g, micros_100, abv, substance, serving)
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
         coalesce(k.serving, f.serving)
  from jsonb_array_elements(p_items) with ordinality as t(i, ord)
  join foods f on f.id = (t.i ->> 'food_id')::uuid
  left join lateral jsonb_populate_record(null::food_entry_items, v_kept -> f.id::text) as k on true
  on conflict (id) do update set
    entry_id = excluded.entry_id, food_id = excluded.food_id, position = excluded.position,
    name = excluded.name, grams = excluded.grams, unit = excluded.unit,
    kcal_100g = excluded.kcal_100g, protein_100g = excluded.protein_100g, carbs_100g = excluded.carbs_100g,
    fat_100g = excluded.fat_100g, fiber_100g = excluded.fiber_100g, micros_100 = excluded.micros_100,
    abv = excluded.abv, substance = excluded.substance, serving = excluded.serving;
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
