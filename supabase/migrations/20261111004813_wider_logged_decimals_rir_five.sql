-- Batch E4 (2026-11-11): room for what is logged, as entered. Widening
-- only: every stored value fits as it is, nothing changes.
--
-- 1. RIR (reps in reserve) 0–5, was 0–4.
-- 2. ABV with two decimals (4.75 %), was one: foods.abv and the label
--    snapshot food_entry_items.abv, numeric(4,1) → numeric(5,2). The check
--    0–100 stays.
-- 3. An intake's strength with three decimals (0.125 mg), was two:
--    intake_products.strength and intake_entries.strength, numeric(7,2) →
--    numeric(8,3) (the same five digits before the point).

alter table public.sets drop constraint sets_rir_check;
alter table public.sets add constraint sets_rir_check check (rir between 0 and 5);

alter table public.foods alter column abv type numeric(5, 2);
alter table public.food_entry_items alter column abv type numeric(5, 2);

alter table public.intake_products alter column strength type numeric(8, 3);
alter table public.intake_entries alter column strength type numeric(8, 3);
