-- Re-pull 120 days of Oura days once (2026-11-16 fix). Each daily cron
-- wrote the first day of its 7-day window without that night's sleep
-- period (Oura's sleep list matches the day a sleep began), so most nights
-- since late October lost their bedtime, wake time and sleep stages. With
-- the sync fixed, clearing this makes the next sync the one-time 120-day
-- pull again, which rewrites those days with their sleep. Data only.
update public.oura_connection
  set activity_backfill_at = null;
