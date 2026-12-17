-- The calorie goal can be a deficit or a surplus: deficit_kcal keeps its
-- name and becomes signed (positive = eat below maintenance, negative = a
-- surplus above it, 0 = maintain), up to 1 000 kcal either way.
-- daily_goals.deficit_kcal has no check, so a snapshot takes the sign as is.
alter table public.nutrition_targets
  drop constraint nutrition_targets_deficit_kcal_check;

alter table public.nutrition_targets
  add constraint nutrition_targets_deficit_kcal_check
    check (deficit_kcal between -1000 and 1000);
