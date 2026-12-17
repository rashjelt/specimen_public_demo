-- iPhone app, step 1b (docs/ios-native-plan.md → Change tracking, One pull
-- call): the phone pulls only what changed since its last sync.
--
-- 1. Every synced table (the 34 in the phone's MirrorSchema.swift; not
--    oura_documents, oura_tokens, oura_oauth_states) gets `updated_at` and
--    `change_xid`, stamped by a trigger with the writing transaction's id
--    (`pg_current_xact_id()`). An update that changes nothing keeps its
--    stamp, so a rewrite of unchanged rows causes no churn.
-- 2. Deleted rows leave a tombstone in `deleted_records` (table, primary key
--    as jsonb, change_xid, time), written by statement-level triggers, so a
--    cascade or a bulk delete costs one insert per statement. Re-inserting
--    the same key removes its tombstone, so a deletion never outlives the
--    row that came back. Tombstones are pruned after 90 days by the daily
--    cron (`prune_deleted_records`); `sync_horizon` remembers the newest
--    pruned one, and a phone further behind is told to download in full.
-- 3. `sync_pull(since, after, limit)`: changed rows and deletions of every
--    synced table from one snapshot (a STABLE function: every query in it
--    sees the calling statement's snapshot), plus the new watermark
--    `pg_snapshot_xmin(pg_current_snapshot())`. Every transaction below it
--    has finished, so pulling `change_xid >= watermark` next time can't miss
--    a late commit. Paged in keyset order (change_xid, table, primary key).
-- 4. Optional child ids in the functions that replace a parent's children:
--    items with ids are upserted and only the missing ones deleted; without
--    ids, the old delete + insert. The web app sends no ids and is
--    unchanged.
--
-- Timestamps inside the jsonb keys and rows are written in UTC (the
-- functions set TimeZone), the same text PostgREST sends, so the phone can
-- match a tombstone to the row it downloaded.

-- Tombstones -----------------------------------------------------------------

create table public.deleted_records (
  user_id     uuid not null,          -- no foreign key: a user's own deletion cascades here
  table_name  text not null,
  pk          jsonb not null,
  change_xid  bigint not null,
  deleted_at  timestamptz not null default now(),
  primary key (table_name, pk)
);

create index deleted_records_pull_idx on public.deleted_records (user_id, change_xid);
create index deleted_records_age_idx on public.deleted_records (user_id, deleted_at);

alter table public.deleted_records enable row level security;

-- Read only: the triggers write it (security definer), the cron prunes it.
create policy "own rows" on public.deleted_records
  for select using (user_id = auth.uid());

-- The newest change_xid pruned from deleted_records, per user: a phone whose
-- watermark isn't above it may have missed a deletion.
create table public.sync_horizon (
  user_id         uuid primary key references auth.users (id) on delete cascade,
  pruned_through  bigint not null
);

alter table public.sync_horizon enable row level security;

create policy "own rows" on public.sync_horizon
  for select using (user_id = auth.uid());

-- Trigger functions -----------------------------------------------------------

-- A row's primary key as jsonb, from the row as jsonb and the key's columns.
create function public.sync_pk(p_row jsonb, p_keys text[])
returns jsonb
language sql
immutable
set search_path = ''
as $$
  select pg_catalog.jsonb_object_agg(k, p_row -> k) from pg_catalog.unnest(p_keys) as k
$$;

-- Before insert or update, per row. No SET clause (it would run for every
-- row of a bulk write); nothing in it depends on search_path or time zone.
create function public.sync_stamp()
returns trigger
language plpgsql
as $$
begin
  if tg_op = 'UPDATE' and new is not distinct from old then
    return new;
  end if;
  new.change_xid := pg_catalog.pg_current_xact_id()::text::bigint;
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

-- After delete, per statement: one tombstone per deleted row.
create function public.sync_deleted()
returns trigger
language plpgsql
security definer
set search_path = ''
set "TimeZone" = 'UTC'
as $$
begin
  insert into public.deleted_records (user_id, table_name, pk, change_xid)
  select (pg_catalog.to_jsonb(g) ->> 'user_id')::uuid, tg_table_name,
         public.sync_pk(pg_catalog.to_jsonb(g), tg_argv),
         pg_catalog.pg_current_xact_id()::text::bigint
    from gone g
  on conflict (table_name, pk) do update
    set user_id = excluded.user_id, change_xid = excluded.change_xid, deleted_at = excluded.deleted_at;
  return null;
end;
$$;

-- After insert, per statement: a key that comes back loses its tombstone.
create function public.sync_inserted()
returns trigger
language plpgsql
security definer
set search_path = ''
set "TimeZone" = 'UTC'
as $$
begin
  if exists (select 1 from public.deleted_records d where d.table_name = tg_table_name) then
    delete from public.deleted_records d
     using added a
     where d.table_name = tg_table_name
       and d.pk = public.sync_pk(pg_catalog.to_jsonb(a), tg_argv);
  end if;
  return null;
end;
$$;

-- After an update that changes a primary key (the trigger's WHEN clause):
-- the old key is gone, the new one is back.
create function public.sync_pk_moved()
returns trigger
language plpgsql
security definer
set search_path = ''
set "TimeZone" = 'UTC'
as $$
begin
  insert into public.deleted_records (user_id, table_name, pk, change_xid)
  values ((pg_catalog.to_jsonb(old) ->> 'user_id')::uuid, tg_table_name,
          public.sync_pk(pg_catalog.to_jsonb(old), tg_argv),
          pg_catalog.pg_current_xact_id()::text::bigint)
  on conflict (table_name, pk) do update
    set user_id = excluded.user_id, change_xid = excluded.change_xid, deleted_at = excluded.deleted_at;
  delete from public.deleted_records
   where table_name = tg_table_name and pk = public.sync_pk(pg_catalog.to_jsonb(new), tg_argv);
  return null;
end;
$$;

-- Change tracking on one table: the two columns, the pull index and the four
-- triggers. For migrations only (a new synced table calls it); nobody else
-- may run it.
create function public.sync_track(p_table regclass)
returns void
language plpgsql
set search_path = public
as $$
declare
  v_name text;
  v_keys text[];
  v_args text;
  v_when text;
begin
  select c.relname into v_name from pg_class c where c.oid = p_table;
  select array_agg(a.attname::text order by k.ord) into v_keys
    from pg_index i
    cross join lateral unnest(i.indkey) with ordinality as k(attnum, ord)
    join pg_attribute a on a.attrelid = i.indrelid and a.attnum = k.attnum
   where i.indrelid = p_table and i.indisprimary;
  if v_keys is null then
    raise exception '% has no primary key', v_name;
  end if;
  v_args := (select string_agg(quote_literal(k), ', ') from unnest(v_keys) as k);
  v_when := (select string_agg(format('old.%1$I is distinct from new.%1$I', k), ' or ') from unnest(v_keys) as k);

  -- now() and 0 are fixed defaults: adding the columns rewrites nothing.
  execute format(
    'alter table %s add column if not exists updated_at timestamptz not null default now(),
                    add column if not exists change_xid bigint not null default 0', p_table);
  execute format('create index %I on %s (user_id, change_xid)', v_name || '_change_xid_idx', p_table);
  -- "zz_": after any other BEFORE trigger that edits the row.
  execute format(
    'create trigger zz_sync_stamp before insert or update on %s
       for each row execute function public.sync_stamp()', p_table);
  execute format(
    'create trigger zz_sync_deleted after delete on %s referencing old table as gone
       for each statement execute function public.sync_deleted(%s)', p_table, v_args);
  execute format(
    'create trigger zz_sync_inserted after insert on %s referencing new table as added
       for each statement execute function public.sync_inserted(%s)', p_table, v_args);
  execute format(
    'create trigger zz_sync_pk_moved after update on %s
       for each row when (%s) execute function public.sync_pk_moved(%s)', p_table, v_when, v_args);
end;
$$;

revoke execute on function public.sync_track(regclass) from public, anon, authenticated, service_role;

do $$
declare
  t text;
begin
  foreach t in array array[
    'body_weights', 'daily_goals', 'exercises', 'food_day_marks', 'food_entries', 'food_entry_items',
    'foods', 'health_daily', 'hrv_samples', 'intake_entries', 'intake_products', 'intake_routine_items',
    'intake_routine_schedules', 'intake_routine_skips', 'meal_items', 'meal_suggestions', 'meals',
    'nights', 'nutrition_targets', 'nutrition_targets_history', 'oura_connection', 'oura_daily',
    'photo_settings', 'profile', 'profile_history', 'progress_photos', 'resting_hr', 'runs', 'sets',
    'sleep_segments', 'template_exercises', 'workout_sessions', 'workout_templates', 'workouts'
  ] loop
    perform public.sync_track(('public.' || t)::regclass);
  end loop;
end;
$$;

-- The history triggers ignored an update that only moved updated_at; they
-- ignore the new stamp too, and don't copy it into the history.
create or replace function public.keep_history()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if tg_op = 'UPDATE'
     and to_jsonb(new) - 'updated_at' - 'change_xid' = to_jsonb(old) - 'updated_at' - 'change_xid' then
    return new;
  end if;
  if tg_table_name = 'nutrition_targets' then
    insert into nutrition_targets_history (user_id, data) values (new.user_id, to_jsonb(new) - 'change_xid');
  else
    insert into profile_history (user_id, data) values (new.user_id, to_jsonb(new) - 'change_xid');
  end if;
  return new;
end;
$$;

-- The pull ------------------------------------------------------------------

-- The watermark to store before a full download: whatever commits after it
-- has change_xid >= it and comes with the next pull.
create function public.sync_watermark()
returns bigint
language sql
stable
security invoker
as $$
  select pg_snapshot_xmin(pg_current_snapshot())::text::bigint
$$;

-- p_since: the watermark of the last pull (or of the full download).
-- p_after: null on the first page, else the previous answer's "next".
-- Answer: { watermark, full, changes: [{ t, x, k, d, r }], next }, where t
-- is the table, x the change_xid, k the primary key, d true for a deletion
-- (r null) and r the row as PostgREST sends it. "full": true = the
-- tombstones you'd need are pruned: download everything again. Keep the
-- first page's watermark; apply the changes in order (a deletion and a
-- re-insert of one key come in change_xid order).
create function public.sync_pull(p_since bigint, p_after jsonb default null, p_limit int default 1000)
returns jsonb
language plpgsql
stable
security invoker
set search_path = public
set "TimeZone" = 'UTC'
as $$
declare
  v_watermark bigint := pg_snapshot_xmin(pg_current_snapshot())::text::bigint;
  v_x bigint := coalesce((p_after ->> 'x')::bigint, -1);
  v_t text := coalesce(p_after ->> 't', '');
  v_k jsonb := coalesce(p_after -> 'k', 'null'::jsonb);
  v_limit int := least(greatest(coalesce(p_limit, 1000), 1), 5000);
  v_from bigint;
  v_parts text;
  v_changes jsonb;
  v_n int;
  v_last jsonb;
begin
  if p_since is null or p_since < 0 then
    raise exception 'sync_pull needs the last watermark' using errcode = '22023';
  end if;
  if p_since <= coalesce((select pruned_through from sync_horizon where user_id = auth.uid()), -1) then
    return jsonb_build_object('watermark', v_watermark, 'full', true, 'changes', '[]'::jsonb, 'next', null);
  end if;
  v_from := greatest(p_since, v_x);

  -- One sub-select per tracked table (each with its own limit, read from
  -- its (user_id, change_xid) index), and the tombstones.
  select string_agg(format(
    $q$(select %1$L::text as t, r.change_xid as x, sync_pk(to_jsonb(r), %2$L::text[]) as k,
               false as d, to_jsonb(r) as r
          from %1$I r
         where r.change_xid >= %3$s
           and (r.change_xid > %4$s or (%1$L::text, sync_pk(to_jsonb(r), %2$L::text[])) > (%5$L::text, %6$L::jsonb))
         order by 2, 3
         limit %7$s)$q$,
    s.name, s.keys, v_from, v_x, v_t, v_k, v_limit), ' union all ')
    into v_parts
    from (
      select c.relname::text as name, array_agg(a.attname::text order by k.ord) as keys
        from pg_trigger tg
        join pg_class c on c.oid = tg.tgrelid
        join pg_namespace n on n.oid = c.relnamespace
        join pg_index i on i.indrelid = c.oid and i.indisprimary
        cross join lateral unnest(i.indkey) with ordinality as k(attnum, ord)
        join pg_attribute a on a.attrelid = c.oid and a.attnum = k.attnum
       where tg.tgname = 'zz_sync_stamp' and n.nspname = 'public'
       group by c.relname
    ) s;

  v_parts := v_parts || format(
    $q$ union all
       (select d.table_name, d.change_xid, d.pk, true, null::jsonb
          from deleted_records d
         where d.change_xid >= %1$s
           and (d.change_xid > %2$s or (d.table_name, d.pk) > (%3$L::text, %4$L::jsonb))
         order by 2, 1, 3
         limit %5$s)$q$,
    v_from, v_x, v_t, v_k, v_limit);

  execute format(
    $q$select coalesce(jsonb_agg(jsonb_build_object('t', t, 'x', x, 'k', k, 'd', d, 'r', r) order by x, t, k), '[]'::jsonb),
              count(*)::int
         from (select * from (%s) u order by x, t, k limit %s) p$q$,
    v_parts, v_limit)
    into v_changes, v_n;

  if v_n >= v_limit then
    v_last := v_changes -> -1;
  end if;
  return jsonb_build_object(
    'watermark', v_watermark,
    'full', false,
    'changes', v_changes,
    'next', case when v_last is null then null
                 else jsonb_build_object('x', v_last -> 'x', 't', v_last -> 't', 'k', v_last -> 'k') end);
end;
$$;

-- Daily cron: tombstones over 90 days old go; the newest gone one is the
-- horizon. Service role only.
create function public.prune_deleted_records(p_user_id uuid)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_max bigint;
begin
  with gone as (
    delete from deleted_records
     where user_id = p_user_id and deleted_at < now() - interval '90 days'
    returning change_xid
  )
  select max(change_xid) into v_max from gone;
  if v_max is not null then
    insert into sync_horizon (user_id, pruned_through) values (p_user_id, v_max)
    on conflict (user_id) do update set pruned_through = greatest(sync_horizon.pruned_through, excluded.pruned_through);
  end if;
end;
$$;

revoke execute on function public.prune_deleted_records(uuid) from public, anon, authenticated;
grant execute on function public.prune_deleted_records(uuid) to service_role;

-- Optional child ids -----------------------------------------------------------
-- Ids given (the phone, from 1c): upsert by id, delete only the children
-- left out; an unchanged child isn't rewritten (its stamp stays). No ids
-- (the web app): delete + insert as before.

-- An item's id, null when not given.
create function public.child_id(p_item jsonb)
returns uuid
language sql
immutable
set search_path = ''
as $$
  select nullif(p_item ->> 'id', '')::uuid
$$;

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
  -- The serving sizes this entry was logged with, per food (kept on a rewrite).
  select jsonb_object_agg(food_id::text, serving) into v_kept
    from food_entry_items
   where entry_id = p_entry_id and food_id is not null and serving is not null;

  v_ids := array(select child_id(t.i) from jsonb_array_elements(p_items) as t(i) where child_id(t.i) is not null);
  if cardinality(v_ids) > 0 then
    delete from food_entry_items where entry_id = p_entry_id and id <> all (v_ids);
  else
    delete from food_entry_items where entry_id = p_entry_id;
  end if;

  insert into food_entry_items
    (id, entry_id, food_id, position, name, grams, unit,
     kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g, micros_100, abv, substance, serving)
  select coalesce(child_id(t.i), gen_random_uuid()), p_entry_id, f.id, (t.ord - 1)::int, f.name,
         (t.i ->> 'grams')::numeric, f.unit,
         f.kcal_100g, f.protein_100g, f.carbs_100g, f.fat_100g, f.fiber_100g, f.micros, f.abv, f.substance,
         coalesce((v_kept ->> f.id::text)::numeric, f.serving)
  from jsonb_array_elements(p_items) with ordinality as t(i, ord)
  join foods f on f.id = (t.i ->> 'food_id')::uuid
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

-- A saved meal, new or replaced. A given p_meal_id that doesn't exist yet
-- is created with that id (the phone names its meals offline); before, it
-- failed on the items.
create or replace function public.save_meal(p_meal_id uuid, p_name text, p_items jsonb)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id uuid := coalesce(p_meal_id, gen_random_uuid());
  v_ids uuid[];
begin
  insert into meals (id, name) values (v_id, p_name)
  on conflict (id) do update set name = excluded.name;

  v_ids := array(select child_id(t.i) from jsonb_array_elements(p_items) as t(i) where child_id(t.i) is not null);
  if cardinality(v_ids) > 0 then
    delete from meal_items where meal_id = v_id and id <> all (v_ids);
  else
    delete from meal_items where meal_id = v_id;
  end if;

  insert into meal_items (id, meal_id, food_id, position, grams)
  select coalesce(child_id(t.i), gen_random_uuid()), v_id, (t.i ->> 'food_id')::uuid, (t.ord - 1)::int,
         (t.i ->> 'grams')::numeric
  from jsonb_array_elements(p_items) with ordinality as t(i, ord)
  on conflict (id) do update set
    meal_id = excluded.meal_id, food_id = excluded.food_id, position = excluded.position, grams = excluded.grams;

  return v_id;
end;
$$;

create or replace function public.save_session_sets(p_session_id uuid, p_sets jsonb, p_finished_at timestamptz default null)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_ids uuid[];
begin
  -- Lock the session so two saves of it (e.g. an outbox replay and a tap)
  -- run one after the other instead of interleaving.
  perform 1 from workout_sessions where id = p_session_id for update;
  if not found and jsonb_array_length(p_sets) > 0 then
    raise exception 'Session not found' using errcode = 'P0002';
  end if;

  v_ids := array(select child_id(x) from jsonb_array_elements(p_sets) as x where child_id(x) is not null);
  if cardinality(v_ids) > 0 then
    delete from sets where session_id = p_session_id and id <> all (v_ids);
  else
    delete from sets where session_id = p_session_id;
  end if;

  insert into sets (id, session_id, exercise_id, position, reps, weight_kg, is_warmup, rir, done_at)
  select coalesce(child_id(x), gen_random_uuid()),
         p_session_id,
         (x ->> 'exercise_id')::uuid,
         coalesce((x ->> 'position')::int, 0),
         (x ->> 'reps')::int,
         (x ->> 'weight_kg')::numeric,
         coalesce((x ->> 'is_warmup')::boolean, false),
         (x ->> 'rir')::int,
         (x ->> 'done_at')::timestamptz
  from jsonb_array_elements(p_sets) as x
  on conflict (id) do update set
    session_id = excluded.session_id, exercise_id = excluded.exercise_id, position = excluded.position,
    reps = excluded.reps, weight_kg = excluded.weight_kg, is_warmup = excluded.is_warmup,
    rir = excluded.rir, done_at = excluded.done_at;

  update workout_sessions s
     set started_at = coalesce(
           (select min(done_at) from sets where session_id = p_session_id),
           s.started_at),
         finished_at = coalesce(
           p_finished_at,
           greatest(s.finished_at, (select max(done_at) from sets where session_id = p_session_id))),
         plan = coalesce(s.plan, (
           select jsonb_agg(jsonb_build_object(
                    'exercise_id', te.exercise_id, 'position', te.position,
                    'target_sets', te.target_sets, 'rep_low', te.rep_low, 'rep_high', te.rep_high)
                  order by te.position)
             from template_exercises te
            where te.template_id = s.template_id))
   where s.id = p_session_id;
end;
$$;

-- set_routine_items already takes the phone's ids (upsert, missing ones
-- deleted). delete_substance and set_supplement_daily only delete rows or
-- move them by id, creating none: their deletions reach the phone as
-- tombstones. Unchanged.

-- A schedule: with p_id it keeps that id (an edit is an update, not a new row).
drop function public.set_routine_schedule(uuid, uuid, numeric, date);

create function public.set_routine_schedule(
  p_product_id uuid,
  p_food_id uuid,
  p_every_days numeric,
  p_start_day date,
  p_id uuid default null
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  delete from intake_routine_schedules
   where ((p_product_id is not null and product_id = p_product_id)
       or (p_food_id is not null and food_id = p_food_id))
     and (p_id is null or p_every_days is null or id <> p_id);
  if p_every_days is not null then
    insert into intake_routine_schedules (id, product_id, food_id, every_days, start_day)
    values (coalesce(p_id, gen_random_uuid()), p_product_id, p_food_id, p_every_days, p_start_day)
    on conflict (id) do update set
      product_id = excluded.product_id, food_id = excluded.food_id,
      every_days = excluded.every_days, start_day = excluded.start_day;
  end if;
end;
$$;

-- save_food: the No list row it may add takes p_routine_item_id.
drop function public.save_food(uuid, jsonb, boolean);

create function public.save_food(
  p_id uuid, p_food jsonb, p_place boolean default false, p_routine_item_id uuid default null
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
    update food_entry_items set
      name = v_new.name, unit = v_new.unit, kcal_100g = v_new.kcal_100g,
      protein_100g = v_new.protein_100g, carbs_100g = v_new.carbs_100g, fat_100g = v_new.fat_100g,
      fiber_100g = v_new.fiber_100g, micros_100 = v_new.micros, abv = v_new.abv, substance = v_new.substance
     where food_id = v_id;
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

-- change_template_exercise: an added template row takes p_id.
drop function public.change_template_exercise(uuid, uuid, uuid);

create function public.change_template_exercise(p_template_id uuid, p_from uuid, p_to uuid, p_id uuid default null)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  perform 1 from workout_templates where id = p_template_id for update;
  if not found then
    raise exception 'Template not found' using errcode = '22023';
  end if;

  if p_to is not null and exists (select 1 from template_exercises where template_id = p_template_id and exercise_id = p_to) then
    if p_from is not null and p_from <> p_to then
      delete from template_exercises where template_id = p_template_id and exercise_id = p_from;
    end if;
    return;
  end if;

  if p_from is not null and p_to is not null then
    update template_exercises set exercise_id = p_to where template_id = p_template_id and exercise_id = p_from;
    if found then
      return;
    end if;
  end if;

  if p_to is not null then
    insert into template_exercises (id, template_id, exercise_id, position, target_sets, rep_low, rep_high)
    select coalesce(p_id, gen_random_uuid()), p_template_id, p_to, coalesce(max(position) + 1, 0), 3, 8, 12
      from template_exercises where template_id = p_template_id;
  elsif p_from is not null then
    delete from template_exercises where template_id = p_template_id and exercise_id = p_from;
  end if;
end;
$$;
