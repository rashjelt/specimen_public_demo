-- Settings → Train → Show RIR off by default (keho, 2026-11-13): a new
-- profile starts without the RIR column, and the existing profile is
-- switched off once. Off only hides: the RIR logged on sets stays saved.
-- The update stamps the row's change_xid (sync tracking), so the phone
-- pulls the change; the profile_history trigger keeps it.

alter table public.profile
  alter column show_rir set default false;

update public.profile set show_rir = false where show_rir;
