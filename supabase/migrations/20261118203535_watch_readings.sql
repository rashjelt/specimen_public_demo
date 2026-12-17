-- Apple Health step 3 (docs/apple-health-plan.md, 19a): three readings the
-- Apple Watch records, saved for later and counted nowhere yet. One row per
-- Apple Health sample, as the Watch recorded it:
--   vo2_max            ml/kg/min (cardio fitness, outdoor walks and runs)
--   breathing_rate     breaths/min (measured during sleep)
--   wrist_temperature  °C, the sleeping wrist temperature (Series 8 and later)
-- The phone names each row's id: the Apple Health sample's own id, so a
-- re-import updates the row and a deletion in Apple Health deletes it.
-- `device` is the Watch's hardware model ("Watch7,1"). Only the Watch's own
-- samples come here (Oura and the iPhone write to Apple Health too).

create table public.watch_readings (
  id           uuid primary key,
  user_id      uuid not null default auth.uid()
                 references auth.users (id) on delete cascade,
  kind         text not null
                 check (kind in ('vo2_max', 'breathing_rate', 'wrist_temperature')),
  measured_at  timestamptz not null,
  ended_at     timestamptz,
  value        double precision not null check (value > 0),
  device       text,
  created_at   timestamptz not null default now()
);

create index watch_readings_user_time_idx
  on public.watch_readings (user_id, kind, measured_at desc);

alter table public.watch_readings enable row level security;

create policy "own rows" on public.watch_readings
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Synced to the phone like every other table it reads.
select public.sync_track('public.watch_readings'::regclass);
