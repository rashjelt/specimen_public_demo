-- One Daily list: a tick on it is logged as 'daily', so every log keeps the
-- list it was really ticked on. Logs ticked on AM or PM before the switch
-- stay 'am' and 'pm'; nothing already logged changes.
alter table public.intake_entries
  drop constraint intake_entries_routine_check,
  add constraint intake_entries_routine_check check (routine in ('am', 'pm', 'daily'));

alter table public.food_entries
  drop constraint food_entries_routine_check,
  add constraint food_entries_routine_check check (routine in ('am', 'pm', 'daily'));
