-- Settings: three on/off switches, all on by default. Show RIR (Train: off
-- hides the RIR column and ✓ fills none), Show Supplements (Substances: off
-- hides supplements on Substances, Today and Insights) and Show Progress
-- photos (Body, Today's photo day and the reminder). Off only hides: every
-- logged value stays saved. The profile_history trigger keeps their changes.
alter table public.profile
  add column show_rir boolean not null default true,
  add column show_supplements boolean not null default true,
  add column show_photos boolean not null default true;
