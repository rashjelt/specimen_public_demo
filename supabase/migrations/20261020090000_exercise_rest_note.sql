-- Per-exercise rest time (auto-starts the rest timer after a set) and a
-- short note (machine numbers, seat position). RLS on exercises applies.
alter table public.exercises
  add column rest_seconds int not null default 60
    check (rest_seconds between 15 and 600),
  add column note text
    check (note is null or char_length(note) <= 200);
