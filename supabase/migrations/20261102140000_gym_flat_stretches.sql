-- Gym calories (2026-11-02): each Oura day's flat stretches (an imported
-- Watch workout spread evenly over its minutes) and the day's usual awake
-- minute, from Oura's minute data at sync. A Train session that overlaps a
-- stretch takes it out of the day (lib/metrics/gym.ts). Shape:
-- {"stretches": [{"start": iso, "end": iso, "met": n}], "usual": n}.
alter table public.oura_daily add column flat_stretches jsonb;
