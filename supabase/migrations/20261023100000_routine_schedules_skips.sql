-- Supplements: how often an item is due, and skipping a day (your requests,
-- 2026-10-23). A schedule belongs to the supplement, not to one list: on
-- Both it's due on AM and PM the same days. No row = daily. Due days are
-- counted from start_day: day n is due when some k·every_days rounds down
-- to n (3,5 = twice a week). A skip says "not taken" on one list for one
-- food day; the item leaves the list. Same single-user pattern: user_id
-- defaults to auth.uid(), RLS per row.

create table public.intake_routine_schedules (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid()
                references auth.users (id) on delete cascade,
  product_id  uuid references public.intake_products (id) on delete cascade,
  food_id     uuid references public.foods (id) on delete cascade,
  every_days  numeric(4, 1) not null check (every_days >= 1.5 and every_days <= 60),
  start_day   date not null,
  created_at  timestamptz not null default now(),
  check (num_nonnulls(product_id, food_id) = 1),
  unique (user_id, product_id),
  unique (user_id, food_id)
);

alter table public.intake_routine_schedules enable row level security;

create policy "own rows" on public.intake_routine_schedules
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Set or clear (null = daily) an item's schedule; replayed offline as is.
-- Security invoker: RLS applies.
create function public.set_routine_schedule(
  p_product_id uuid,
  p_food_id uuid,
  p_every_days numeric,
  p_start_day date
)
returns void
language plpgsql
security invoker
set search_path = public
as $$
begin
  delete from intake_routine_schedules
   where (p_product_id is not null and product_id = p_product_id)
      or (p_food_id is not null and food_id = p_food_id);
  if p_every_days is not null then
    insert into intake_routine_schedules (product_id, food_id, every_days, start_day)
    values (p_product_id, p_food_id, p_every_days, p_start_day);
  end if;
end;
$$;

create table public.intake_routine_skips (
  id          uuid primary key default gen_random_uuid(),   -- the phone's id (offline replay)
  user_id     uuid not null default auth.uid()
                references auth.users (id) on delete cascade,
  routine     text not null check (routine in ('am', 'pm')),
  product_id  uuid references public.intake_products (id) on delete cascade,
  food_id     uuid references public.foods (id) on delete cascade,
  day         date not null,
  created_at  timestamptz not null default now(),
  check (num_nonnulls(product_id, food_id) = 1),
  unique (user_id, routine, product_id, day),
  unique (user_id, routine, food_id, day)
);

create index intake_routine_skips_user_day_idx on public.intake_routine_skips (user_id, day);

alter table public.intake_routine_skips enable row level security;

create policy "own rows" on public.intake_routine_skips
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
