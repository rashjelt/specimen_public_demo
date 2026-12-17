-- Oura wear time (2026-11-18, your decisions): a finished day teaches
-- maintenance only when the ring was worn at least 80 % of it, and the half
-- hours it was off get your usual activity for that half hour. Oura's daily
-- activity sends both, kept here as sent:
--   non_wear_s:  seconds the ring wasn't worn (`non_wear_time`);
--   class_5_min: its 5-minute classes from the day's 04:00, '0' = not worn.
-- Filled for every saved day from the latest record kept in oura_documents
-- (Phase 14); the sync sets them from now on. No check on the values: a
-- value Oura sends is kept, never refused (a refusal would stop the sync).
alter table public.oura_daily
  add column non_wear_s int,
  add column class_5_min text;

update public.oura_daily d
   set non_wear_s = case when jsonb_typeof(o.data -> 'non_wear_time') = 'number'
                         then round((o.data ->> 'non_wear_time')::numeric)::int end,
       class_5_min = case when jsonb_typeof(o.data -> 'class_5_min') = 'string'
                          then o.data ->> 'class_5_min' end
  from (
    select distinct on (user_id, day) user_id, day, data
      from public.oura_documents
     where kind = 'daily_activity' and day is not null
     order by user_id, day, synced_at desc
  ) o
 where o.user_id = d.user_id and o.day = d.day;
