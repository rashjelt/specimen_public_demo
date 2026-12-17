-- Settings → Train: rest after an exercise's last set (off by default),
-- and Settings → Supplements on Today Tab: whether the AM and PM lists show
-- on Today and when (minutes since midnight; AM until 14:00, PM from 18:00
-- as before). The profile_history trigger keeps their changes.
alter table public.profile
  add column rest_after_last_set boolean not null default false,
  add column today_am boolean not null default true,
  add column today_am_until smallint not null default 840
    check (today_am_until between 300 and 1440 and today_am_until % 30 = 0),
  add column today_pm boolean not null default true,
  add column today_pm_from smallint not null default 1080
    check (today_pm_from between 300 and 1410 and today_pm_from % 30 = 0);
