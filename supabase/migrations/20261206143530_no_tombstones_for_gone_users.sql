-- The audit's Delete all findings, step 1 (docs/audit-delete-all-plan.md,
-- answer 3a): deleting an account writes no tombstones.
--
-- Before, deleting a user from auth.users cascaded into every synced table,
-- and `sync_deleted` wrote a tombstone in `deleted_records` (no foreign key)
-- for each row; delete-account then had to delete them after the account,
-- and a failure there left them for good. Now a deleted row whose user is no
-- longer in auth.users gets none: inside the cascade the user's row is
-- already deleted, so the cascade writes nothing, and delete-account
-- deletes the user last. A delete from any other parent (a workout's sets)
-- or by the user still writes its tombstones, the user being there.
--
-- The rest is the function of 20261108160000_sync_tracking unchanged.
create or replace function public.sync_deleted()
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
   where exists (select 1 from auth.users u where u.id = (pg_catalog.to_jsonb(g) ->> 'user_id')::uuid)
  on conflict (table_name, pk) do update
    set user_id = excluded.user_id, change_xid = excluded.change_xid, deleted_at = excluded.deleted_at;
  return null;
end;
$$;
