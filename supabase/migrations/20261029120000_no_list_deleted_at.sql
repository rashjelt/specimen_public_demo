-- Substances, 2026-10-29 (your requests):
-- 1. "No list": a supplement can sit on no list at all (not AM, PM or As
--    needed): a row on the 'none' list, set as a whole like AM and PM.
-- 2. Deleted items leave for good after 90 days: deleted_at is stamped
--    when an item is archived (Library → Delete) and cleared on Restore;
--    purge_deleted_substances() removes substance items deleted over 90
--    days ago. Logs keep their own copy (name, label snapshot): their
--    links are set to null, never deleted.

alter table public.intake_routine_items drop constraint intake_routine_items_routine_check;
alter table public.intake_routine_items add constraint intake_routine_items_routine_check
  check (routine in ('am', 'pm', 'none'));

alter table public.foods add column deleted_at timestamptz;
alter table public.intake_products add column deleted_at timestamptz;

-- Items already hidden count from today.
update public.foods set deleted_at = now() where archived and substance is not null;
update public.intake_products set deleted_at = now() where archived;

create function public.stamp_deleted_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.archived is distinct from old.archived then
    new.deleted_at := case when new.archived then now() else null end;
  end if;
  return new;
end;
$$;

create trigger foods_deleted_at before update of archived on public.foods
  for each row execute function public.stamp_deleted_at();
create trigger intake_products_deleted_at before update of archived on public.intake_products
  for each row execute function public.stamp_deleted_at();

-- Security invoker: RLS applies, so it only ever touches your own rows.
create function public.purge_deleted_substances()
returns void
language sql
security invoker
set search_path = public
as $$
  delete from foods
   where substance is not null and archived and deleted_at < now() - interval '90 days';
  delete from intake_products
   where archived and deleted_at < now() - interval '90 days';
$$;
