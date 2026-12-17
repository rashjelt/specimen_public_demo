-- Blood pressure on Body (batch C, 2026-11-11): a home reading, saved as
-- typed. Systolic and diastolic in whole mmHg (what home monitors show),
-- an optional pulse, when it was measured, an optional note on the
-- situation ("fasted, no stimulants") and when it was logged (sent from
-- the phone). A value outside the limits is refused, never altered.
-- The phone names each reading's id, so a resent insert is the same row.
-- Off by default: profile.show_blood_pressure (Settings → Body).

create table public.blood_pressure_readings (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid()
                 references auth.users (id) on delete cascade,
  measured_at  timestamptz not null,
  systolic     smallint not null check (systolic between 50 and 300),
  diastolic    smallint not null check (diastolic between 30 and 200),
  pulse        smallint check (pulse between 20 and 250),
  note         text check (note is null or char_length(note) between 1 and 200),
  source       text not null default 'manual'
                 check (source in ('manual', 'apple_health')),
  created_at   timestamptz not null default now(),
  constraint blood_pressure_systolic_above_diastolic check (systolic > diastolic)
);

create index blood_pressure_readings_user_time_idx
  on public.blood_pressure_readings (user_id, measured_at desc);

alter table public.blood_pressure_readings enable row level security;

create policy "own rows" on public.blood_pressure_readings
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Synced to the phone like every other logged table.
select public.sync_track('public.blood_pressure_readings'::regclass);

alter table public.profile
  add column show_blood_pressure boolean not null default false;
