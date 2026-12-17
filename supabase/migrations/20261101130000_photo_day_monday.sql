-- Progress photo day on Mondays by default (your request, 2026-11-01), so
-- moving it a day stays in the same week. Sunday (the old default) moves to
-- Monday; any other day you picked in Settings stays.
alter table public.photo_settings alter column reminder_weekday set default 1;
update public.photo_settings set reminder_weekday = 1 where reminder_weekday = 7;
