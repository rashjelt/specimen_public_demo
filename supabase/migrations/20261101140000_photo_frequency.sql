-- How often progress photos are due (Settings → Progress photos): every 2
-- weeks, once a week (as before) or twice a week. second_weekday is the
-- second day for twice a week; cycle_start is the Monday of a photo week
-- for every 2 weeks.
alter table public.photo_settings
  add column frequency text not null default 'weekly'
    check (frequency in ('biweekly', 'weekly', 'twice')),
  add column second_weekday int not null default 4 check (second_weekday between 1 and 7),
  add column cycle_start date check (cycle_start is null or extract(isodow from cycle_start) = 1),
  add constraint photo_twice_two_days check (frequency <> 'twice' or second_weekday <> reminder_weekday);
