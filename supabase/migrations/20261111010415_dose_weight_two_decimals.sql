-- Batch E3 (2026-11-11): a supplement dose's weight with two decimals
-- (1.43 g), was one. Widening only: every stored value fits as it is,
-- nothing changes.
--
-- The amounts and servings of foods share these columns, so all five go
-- numeric(6,1) → numeric(7,2) (the same five digits before the point):
-- foods.serving, foods.default_grams, food_entry_items.grams,
-- food_entry_items.serving, meal_items.grams. The checks (> 0) stay.
-- Ingredients and drinks stay at 0.1 g/ml: keho keeps that itself.

alter table public.foods alter column serving type numeric(7, 2);
alter table public.foods alter column default_grams type numeric(7, 2);
alter table public.food_entry_items alter column grams type numeric(7, 2);
alter table public.food_entry_items alter column serving type numeric(7, 2);
alter table public.meal_items alter column grams type numeric(7, 2);
