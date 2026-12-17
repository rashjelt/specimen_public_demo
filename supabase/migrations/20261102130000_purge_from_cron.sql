-- Review 2026-11-02 (A3): deleted Substances items over 90 days old were
-- purged whenever the Library page rendered (and was prefetched). The
-- daily cron does it now, for the owner it's given; only the service role
-- may call it.
drop function public.purge_deleted_substances();

create function public.purge_deleted_substances(p_user_id uuid)
returns void
language sql
security invoker
set search_path = public
as $$
  delete from foods
   where user_id = p_user_id and substance is not null and archived and deleted_at < now() - interval '90 days';
  delete from intake_products
   where user_id = p_user_id and archived and deleted_at < now() - interval '90 days';
$$;

revoke execute on function public.purge_deleted_substances(uuid) from public, anon, authenticated;
grant execute on function public.purge_deleted_substances(uuid) to service_role;
