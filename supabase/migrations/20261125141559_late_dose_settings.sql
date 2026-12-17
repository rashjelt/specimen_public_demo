-- Late doses (docs/late-doses-plan.md step 2, 2026-11-25): two more settings
-- under a supplement's Affects sleep switch, on Library items
-- (intake_products) and on foods with Supplement on:
--
-- half_life_hours: the item's half-life in hours, as typed (optional; null =
--   none). With one, a night is late by the amount left at sleep; without,
--   by a dose within affects_sleep_hours. Above 0 and at most 100.
-- sleep_effect: null = negative (a stimulant), 'positive' = a sleep aid.
--
-- A nicotine product's own "Late within" hours reuse affects_sleep_hours
-- (null = the default 6), so that column needs no change.
--
-- Like the switches, they are set by the phone's own patch and aren't part
-- of the label, so keep_version keeps no version when only they change.

alter table public.intake_products
  add column half_life_hours numeric(5,2)
    check (half_life_hours is null or (half_life_hours > 0 and half_life_hours <= 100)),
  add column sleep_effect text
    check (sleep_effect is null or sleep_effect = 'positive');

alter table public.foods
  add column half_life_hours numeric(5,2)
    check (half_life_hours is null or (half_life_hours > 0 and half_life_hours <= 100)),
  add column sleep_effect text
    check (sleep_effect is null or sleep_effect = 'positive');

create or replace function public.keep_version()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_old jsonb := to_jsonb(old) - 'default_grams' - 'archived' - 'deleted_at' - 'position' - 'updated_at' - 'change_xid'
                 - 'affects_sleep_hours' - 'in_insights' - 'half_life_hours' - 'sleep_effect';
  v_new jsonb := to_jsonb(new) - 'default_grams' - 'archived' - 'deleted_at' - 'position' - 'updated_at' - 'change_xid'
                 - 'affects_sleep_hours' - 'in_insights' - 'half_life_hours' - 'sleep_effect';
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
