-- keho's Oura server moves to the Edge Function `oura` (web removal step 3).
-- Its daily job runs from pg_cron, which calls the function with a bearer
-- secret kept in Vault. The secret is made here, inside the database, so it
-- never appears in the repo or a shell; the function reads it back through
-- `oura_cron_secret()` (service role only) to check the caller. The
-- function's address is in Vault too (`oura_cron_url`, set once with
-- `supabase db query`), so no server address is in the repo.

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
  end if;
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then
    create extension if not exists pg_net;
  end if;
  if not exists (select 1 from vault.secrets where name = 'oura_cron_secret') then
    perform vault.create_secret(
      replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''),
      'oura_cron_secret',
      'Bearer for the daily Oura job (pg_cron to the Edge Function oura)'
    );
  end if;
end
$$;

create or replace function public.oura_cron_secret()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select decrypted_secret from vault.decrypted_secrets where name = 'oura_cron_secret'
$$;

revoke all on function public.oura_cron_secret() from public, anon, authenticated;
grant execute on function public.oura_cron_secret() to service_role;

-- Daily at 07:15 UTC (Vercel's cron runs at 07:00 until step 4 removes it;
-- both are safe together: upserts, a refresh lease). pg_net sends the
-- request after the transaction commits; the job's answer is kept in
-- net._http_response for a while.
select cron.schedule(
  'oura-daily',
  '15 7 * * *',
  $job$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'oura_cron_url'),
    headers := jsonb_build_object(
      'Authorization', 'Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name = 'oura_cron_secret'),
      'Content-Type', 'application/json'
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 120000
  )
  $job$
);
