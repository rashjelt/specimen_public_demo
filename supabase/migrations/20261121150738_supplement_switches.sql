-- Two switches on a supplement (2026-11-21, the user's request), on Library
-- items (intake_products) and on foods with Supplement on:
--
-- affects_sleep_hours: Affects sleep and recovery. Null = off; otherwise
--   the hours before sleep a dose of it marks the night, as typed (the
--   user's choice 13c: hours set per item), at most 24 (the waking day the
--   night's analyses read).
-- in_insights: Show in Insights. False keeps the item out of Insights →
--   Substances and sleep; its logs, micronutrients and the export keep it.
--
-- Both are set by a patch of their own (keho's setSupplementSwitches), so
-- save_food and save_intake_product stay as they are. They aren't part of
-- the label, so keep_version doesn't keep a version when only they change.

alter table public.intake_products
  add column affects_sleep_hours numeric(4,2)
    check (affects_sleep_hours is null or (affects_sleep_hours > 0 and affects_sleep_hours <= 24)),
  add column in_insights boolean not null default true;

alter table public.foods
  add column affects_sleep_hours numeric(4,2)
    check (affects_sleep_hours is null or (affects_sleep_hours > 0 and affects_sleep_hours <= 24)),
  add column in_insights boolean not null default true;

create or replace function public.keep_version()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_old jsonb := to_jsonb(old) - 'default_grams' - 'archived' - 'deleted_at' - 'position' - 'updated_at' - 'change_xid'
                 - 'affects_sleep_hours' - 'in_insights';
  v_new jsonb := to_jsonb(new) - 'default_grams' - 'archived' - 'deleted_at' - 'position' - 'updated_at' - 'change_xid'
                 - 'affects_sleep_hours' - 'in_insights';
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
