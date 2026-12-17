-- The phone fetches Oura itself (local-first plan step 5): the server's
-- daily Oura job goes, with the secret it was called with and the
-- function's address it was sent to. The server keeps only the Oura
-- sign-in (oura_connection, oura_tokens, oura_oauth_states).

do $$
begin
  if exists (select 1 from cron.job where jobname = 'oura-daily') then
    perform cron.unschedule('oura-daily');
  end if;
end
$$;

drop function if exists public.oura_cron_secret();

delete from vault.secrets where name in ('oura_cron_secret', 'oura_cron_url');
