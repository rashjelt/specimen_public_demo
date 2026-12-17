-- Move this week's progress photo day later (Today: swipe left, "Tomorrow").
-- photo_day_from = the day it was due, photo_day_to = the day it moved to.
alter table public.photo_settings
  add column photo_day_from date,
  add column photo_day_to   date,
  add constraint photo_day_postpone_order
    check ((photo_day_from is null) = (photo_day_to is null) and (photo_day_to is null or photo_day_to > photo_day_from));
