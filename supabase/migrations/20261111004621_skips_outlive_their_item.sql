-- Batch E5 (2026-11-11): a skipped supplement was deleted with its item.
-- A deleted supplement is purged after 90 days (purge_deleted_substances),
-- and its skips went with it (on delete cascade), so the record that a dose
-- was skipped that day was lost. Now a skip outlives its item: the item's
-- name is copied into the skip just before the item goes (name, null while
-- the item exists, so a rename needs nothing), and the skip's link is
-- cleared (on delete set null). A skip has at most one item, none once its
-- item is gone. The routine's lists ignore a skip without an item (the web
-- already does: getRoutineSkips). Schedules still go with their item: they
-- are a setting, not a log.

alter table public.intake_routine_skips add column name text;

alter table public.intake_routine_skips
  drop constraint intake_routine_skips_product_id_fkey,
  drop constraint intake_routine_skips_food_id_fkey,
  drop constraint intake_routine_skips_check;

alter table public.intake_routine_skips
  add constraint intake_routine_skips_product_id_fkey
    foreign key (product_id) references public.intake_products (id) on delete set null,
  add constraint intake_routine_skips_food_id_fkey
    foreign key (food_id) references public.foods (id) on delete set null,
  add constraint intake_routine_skips_check check (num_nonnulls(product_id, food_id) <= 1);

-- Runs before the row goes, so the skip still points at it; the foreign key
-- then clears the link. Security invoker: the purge runs as the service role.
create function public.keep_skip_names()
returns trigger
language plpgsql
security invoker
set search_path = public
as $$
begin
  if tg_table_name = 'foods' then
    update intake_routine_skips set name = old.name where food_id = old.id;
  else
    update intake_routine_skips set name = old.name where product_id = old.id;
  end if;
  return old;
end;
$$;

create trigger keep_skip_names
  before delete on public.foods
  for each row execute function public.keep_skip_names();

create trigger keep_skip_names
  before delete on public.intake_products
  for each row execute function public.keep_skip_names();
