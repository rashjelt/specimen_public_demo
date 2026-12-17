-- Phase 3: food logging (ingredients per 100 g → meals → daily entries),
-- nutrition targets, and the runs table (needed now for the running
-- streak; Phase 4 fills it from Apple Health).
-- Same single-user pattern: user_id defaults to auth.uid(), RLS per row.

-- Ingredients: values straight from the food label, per 100 g. ------------
create table public.foods (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid()
                  references auth.users (id) on delete cascade,
  name          text not null,
  kcal_100g     numeric(6, 1) not null check (kcal_100g >= 0),
  protein_100g  numeric(5, 1) not null default 0 check (protein_100g >= 0),
  carbs_100g    numeric(5, 1) not null default 0 check (carbs_100g >= 0),
  fat_100g      numeric(5, 1) not null default 0 check (fat_100g >= 0),
  fiber_100g    numeric(5, 1) check (fiber_100g >= 0),       -- optional
  default_grams numeric(6, 1) check (default_grams > 0),     -- last amount used
  archived      boolean not null default false,              -- hide, keep history
  created_at    timestamptz not null default now()
);

-- Saved meals = named recipes of ingredients with amounts. ----------------
create table public.meals (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid()
                references auth.users (id) on delete cascade,
  name        text not null,
  archived    boolean not null default false,
  created_at  timestamptz not null default now()
);

create table public.meal_items (
  id        uuid primary key default gen_random_uuid(),
  user_id   uuid not null default auth.uid()
              references auth.users (id) on delete cascade,
  meal_id   uuid not null references public.meals (id) on delete cascade,
  food_id   uuid not null references public.foods (id) on delete cascade,
  position  int not null default 0,
  grams     numeric(6, 1) not null check (grams > 0)
);

-- Logged food: one entry per meal/ingredient eaten on a food day. Items
-- snapshot the label values so later edits to a food never rewrite history.
create table public.food_entries (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid()
                references auth.users (id) on delete cascade,
  day         date not null,                 -- food day (rolls over at 04:00)
  name        text not null,
  meal_id     uuid references public.meals (id) on delete set null,
  -- When it was logged, rounded to the nearest 30 min; null when logged
  -- for a past day (time unknown). Drives first/last meal time.
  eaten_at    timestamptz,
  created_at  timestamptz not null default now()
);

create table public.food_entry_items (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid()
                  references auth.users (id) on delete cascade,
  entry_id      uuid not null references public.food_entries (id) on delete cascade,
  food_id       uuid references public.foods (id) on delete set null,
  position      int not null default 0,
  name          text not null,
  grams         numeric(6, 1) not null check (grams > 0),
  kcal_100g     numeric(6, 1) not null,
  protein_100g  numeric(5, 1) not null,
  carbs_100g    numeric(5, 1) not null,
  fat_100g      numeric(5, 1) not null,
  fiber_100g    numeric(5, 1)
);

-- Targets: one row per user. weekly_kcal null = 7 × daily_kcal. ------------
create table public.nutrition_targets (
  user_id          uuid primary key default auth.uid()
                     references auth.users (id) on delete cascade,
  daily_kcal       int check (daily_kcal > 0),
  weekly_kcal      int check (weekly_kcal > 0),
  daily_protein_g  int check (daily_protein_g > 0),
  updated_at       timestamptz not null default now()
);

-- Runs (spec data model). Unique key for the Phase 4 Health upsert. -------
create table public.runs (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid()
                references auth.users (id) on delete cascade,
  started_at  timestamptz not null,
  distance_m  int not null check (distance_m > 0),
  duration_s  int not null check (duration_s > 0),
  avg_hr      int check (avg_hr > 0),
  source      text not null default 'manual'
                check (source in ('manual', 'apple_health')),
  created_at  timestamptz not null default now()
);

create index foods_user_name_idx       on public.foods (user_id, name);
create index meal_items_meal_idx       on public.meal_items (meal_id, position);
create index food_entries_user_day_idx on public.food_entries (user_id, day);
create index food_entry_items_entry_idx on public.food_entry_items (entry_id, position);
create unique index runs_source_time_key on public.runs (user_id, source, started_at);

alter table public.foods             enable row level security;
alter table public.meals             enable row level security;
alter table public.meal_items        enable row level security;
alter table public.food_entries      enable row level security;
alter table public.food_entry_items  enable row level security;
alter table public.nutrition_targets enable row level security;
alter table public.runs              enable row level security;

create policy "own rows" on public.foods
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.meals
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.meal_items
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.food_entries
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.food_entry_items
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.nutrition_targets
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.runs
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Atomic, single-round-trip writes (security invoker → RLS applies). -------
-- p_items: [{"food_id": uuid, "grams": number}, …]; label values are
-- snapshotted from foods, and each food remembers the amount as its default.

create function public.write_food_entry_items(p_entry_id uuid, p_items jsonb)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  delete from food_entry_items where entry_id = p_entry_id;

  insert into food_entry_items
    (entry_id, food_id, position, name, grams,
     kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g)
  select p_entry_id, f.id, (t.ord - 1)::int, f.name, (t.i ->> 'grams')::numeric,
         f.kcal_100g, f.protein_100g, f.carbs_100g, f.fat_100g, f.fiber_100g
  from jsonb_array_elements(p_items) with ordinality as t(i, ord)
  join foods f on f.id = (t.i ->> 'food_id')::uuid;

  update foods f
     set default_grams = (t.i ->> 'grams')::numeric
    from jsonb_array_elements(p_items) as t(i)
   where f.id = (t.i ->> 'food_id')::uuid;
end;
$$;

create function public.log_food_entry(
  p_day date, p_name text, p_meal_id uuid, p_eaten_at timestamptz, p_items jsonb
)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id uuid;
begin
  insert into food_entries (day, name, meal_id, eaten_at)
  values (p_day, p_name, p_meal_id, p_eaten_at)
  returning id into v_id;

  perform write_food_entry_items(v_id, p_items);
  return v_id;
end;
$$;

create function public.update_food_entry(p_entry_id uuid, p_name text, p_items jsonb)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  update food_entries set name = p_name where id = p_entry_id;
  perform write_food_entry_items(p_entry_id, p_items);
end;
$$;

-- Create (p_meal_id null) or replace a saved meal's name and ingredients.
create function public.save_meal(p_meal_id uuid, p_name text, p_items jsonb)
returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_id uuid := p_meal_id;
begin
  if v_id is null then
    insert into meals (name) values (p_name) returning id into v_id;
  else
    update meals set name = p_name where id = v_id;
    delete from meal_items where meal_id = v_id;
  end if;

  insert into meal_items (meal_id, food_id, position, grams)
  select v_id, (t.i ->> 'food_id')::uuid, (t.ord - 1)::int, (t.i ->> 'grams')::numeric
  from jsonb_array_elements(p_items) with ordinality as t(i, ord);

  return v_id;
end;
$$;
