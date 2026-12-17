-- Muscles an exercise trains indirectly (½ set each, fractional counting).
-- null = guessed from the exercise name in the app (lib/metrics/muscles.ts);
-- an array (also empty) = set by hand in the template editor.
-- muscle_group keeps the primary muscle; older rows may still say "Arms",
-- "Legs" or "Shoulders", which the app maps from the name until edited.
-- RLS on exercises applies.
alter table public.exercises
  add column secondary_muscles text[];
