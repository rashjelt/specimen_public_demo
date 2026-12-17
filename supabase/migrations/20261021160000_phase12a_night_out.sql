-- Phase 12a: Night out (docs/phase-12-night-out.md).
-- Anything with calories is a food: drinks, and caffeinated things with
-- calories (an energy drink), are items in the food library shown on the
-- Substances tab. Calorie-free caffeine and nicotine go into a generic
-- intake log that the Substances tab extends later (supplements,
-- medications). A night is a time window whose day overrides the 04:00
-- rollover until it ends.
-- Same single-user pattern: user_id defaults to auth.uid(), RLS per row.

-- Food library items on the Substances tab. --------------------------------
alter table public.foods
  -- The Substances section the food is a one-tap button in.
  add column substance text check (substance in ('alcohol', 'caffeine')),
  -- % vol as printed; only on foods measured in ml.
  add column abv       numeric(4, 1) check (abv >= 0 and abv <= 100),
  -- The amount one tap logs (e.g. 330 ml); default_grams follows the last use.
  add column serving   numeric(6, 1) check (serving > 0),
  -- kcal follows ABV, carbs, protein and fat until you type your own.
  add column kcal_auto boolean not null default false,
  add constraint foods_abv_ml check (abv is null or unit = 'ml'),
  -- Every drink has an ABV (0 for a mixer): that's how logged drinks are told apart.
  add constraint foods_alcohol_abv check (substance is distinct from 'alcohol' or abv is not null);

-- Logged items snapshot the ABV like the other label values.
alter table public.food_entry_items
  add column abv numeric(4, 1);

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
     kcal_100g, protein_100g, carbs_100g, fat_100g, fiber_100g, micros_100, abv)
  select p_entry_id, f.id, (t.ord - 1)::int, f.name, (t.i ->> 'grams')::numeric, f.unit,
         f.kcal_100g, f.protein_100g, f.carbs_100g, f.fat_100g, f.fiber_100g, f.micros, f.abv
  from jsonb_array_elements(p_items) with ordinality as t(i, ord)
  join foods f on f.id = (t.i ->> 'food_id')::uuid;

  update foods f
     set default_grams = (t.i ->> 'grams')::numeric
    from jsonb_array_elements(p_items) as t(i)
   where f.id = (t.i ->> 'food_id')::uuid;
end;
$$;

-- Generic intake log: calorie-free items only. ------------------------------
create table public.intake_products (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid()
                  references auth.users (id) on delete cascade,
  substance     text not null check (substance in ('caffeine', 'nicotine')),
  name          text not null,
  -- What one tap logs: cup, cigarette, pouch, session, mg …
  unit          text not null,
  default_dose  numeric(7, 2) not null default 1 check (default_dose > 0),
  -- Amount per unit in the label catalogue's shape (lib/metrics/micros.ts),
  -- e.g. [{"key":"caffeine","name":"Caffeine","unit":"mg","amount":86}].
  content       jsonb not null default '[]'::jsonb,
  -- Strength as printed: mg per pouch or cigarette, mg/ml or % for a vape.
  strength      numeric(7, 2) check (strength >= 0),
  strength_unit text check (strength_unit in ('mg', 'mg/ml', '%')),
  archived      boolean not null default false,
  position      int not null default 0,
  created_at    timestamptz not null default now(),
  check ((strength is null) = (strength_unit is null))
);

-- Entries snapshot the product (name, unit, content, strength); editing the
-- product refreshes them, never the dose or the time.
create table public.intake_entries (
  id            uuid primary key default gen_random_uuid(),   -- the phone's id (offline replay)
  user_id       uuid not null default auth.uid()
                  references auth.users (id) on delete cascade,
  substance     text not null check (substance in ('caffeine', 'nicotine')),
  product_id    uuid references public.intake_products (id) on delete set null,
  name          text not null,
  unit          text not null,
  dose          numeric(7, 2) not null check (dose > 0),
  content       jsonb not null default '[]'::jsonb,
  strength      numeric(7, 2),
  strength_unit text,
  taken_at      timestamptz not null,
  created_at    timestamptz not null default now()
);

-- Nights: the night's food day lasts until the night ends. ------------------
create table public.nights (
  id            uuid primary key default gen_random_uuid(),   -- the phone's id (offline replay)
  user_id       uuid not null default auth.uid()
                  references auth.users (id) on delete cascade,
  day           date not null,           -- the food day it started on
  started_at    timestamptz not null,
  ended_at      timestamptz,             -- your End tap
  resumed_at    timestamptz,             -- Resume: still out after 3 h without a log
  -- The end used for days (lib/metrics/night.ts): sleep onset, your End
  -- tap, 3 h after the last log, or a time you set on the morning card.
  end_at        timestamptz,
  end_source    text check (end_source in ('sleep', 'tap', 'auto', 'manual')),
  confirmed_at  timestamptz,             -- you answered the morning-after card
  no_sleep      boolean not null default false,   -- left out of sleep and HRV outcomes
  created_at    timestamptz not null default now(),
  check ((end_at is null) = (end_source is null)),
  check (ended_at is null or ended_at >= started_at),
  check (end_at is null or end_at >= started_at)
);

create index intake_products_user_idx on public.intake_products (user_id, substance, position);
create index intake_entries_user_time_idx on public.intake_entries (user_id, taken_at);
create index intake_entries_product_idx on public.intake_entries (product_id);
create index nights_user_start_idx on public.nights (user_id, started_at);
create index food_entries_user_eaten_idx on public.food_entries (user_id, eaten_at);

alter table public.intake_products enable row level security;
alter table public.intake_entries  enable row level security;
alter table public.nights          enable row level security;

create policy "own rows" on public.intake_products
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.intake_entries
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.nights
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Settle a night's end and move food entries to the right day, in one
-- transaction: food eaten from 04:00 the next morning until the end belongs
-- to the night's day, food after the end to the next day. Only the day
-- changes, never an amount. p_boundary = 04:00 local on the day after the
-- night, computed by the app (lib/metrics/night.ts owns the time zone).
-- Security invoker: RLS applies.
create function public.settle_night(
  p_id uuid, p_end_at timestamptz, p_end_source text, p_boundary timestamptz
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_day date;
begin
  update nights set end_at = p_end_at, end_source = p_end_source
   where id = p_id
  returning day into v_day;
  if not found then
    raise exception 'Night not found';
  end if;

  update food_entries set day = v_day
   where day = v_day + 1
     and eaten_at >= p_boundary and eaten_at < p_end_at;

  update food_entries set day = v_day + 1
   where day = v_day
     and eaten_at >= greatest(p_boundary, p_end_at)
     and eaten_at < p_boundary + interval '1 day';
end;
$$;
