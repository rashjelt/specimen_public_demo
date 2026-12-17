-- Phase 12a presets as you changed them (2026-10-21): "Pouch" instead of
-- "Snus / pouch"; Coffee = one full AeroPress (~115 mg, an AeroPress
-- Americano brewed to its instructions, one heaping scoop);
-- a 1 mg nicotine tablet; the energy drink as a 500 ml can with sugar, and
-- a sugar-free 500 ml one (UK labels of a regular and a sugar-free Monster).
-- Data only: touches presets already seeded (matched by their seeded names),
-- and refreshes what was logged of them like a label edit (amounts never
-- change). New users get these from lib/seed.ts. A no-op elsewhere.

update public.intake_products
   set name = 'Pouch'
 where substance = 'nicotine' and name = 'Snus / pouch';

update public.intake_products
   set name = 'Coffee', unit = 'AeroPress', strength = 115, strength_unit = 'mg',
       content = '[{"key":"caffeine","name":"Caffeine","unit":"mg","amount":115}]'::jsonb
 where substance = 'caffeine' and name = 'Black coffee 2 dl';

-- Logged entries take their product's new name and strength (a label edit).
update public.intake_entries e
   set name = p.name, unit = p.unit, content = p.content,
       strength = p.strength, strength_unit = p.strength_unit
  from public.intake_products p
 where e.product_id = p.id
   and p.name in ('Pouch', 'Coffee')
   and (e.name, e.unit) is distinct from (p.name, p.unit);

-- The tablet goes between the pouch and the vape, as in lib/seed.ts.
update public.intake_products
   set position = 5
 where substance = 'nicotine' and name = 'Vape' and position = 4;

insert into public.intake_products
  (user_id, substance, name, unit, default_dose, content, strength, strength_unit, position)
select u.user_id, 'nicotine', 'Tablet', 'tablet', 1,
       '[{"key":"nicotine","name":"Nicotine","unit":"mg","amount":1}]'::jsonb, 1, 'mg', 4
  from (select distinct user_id from public.intake_products) u
 where not exists (
   select 1 from public.intake_products x
    where x.user_id = u.user_id and x.substance = 'nicotine' and x.name = 'Tablet'
 );

-- The seeded energy drink becomes the 500 ml can with sugar.
update public.foods
   set serving = 500, default_grams = 500, kcal_100g = 47, carbs_100g = 11,
       micros = '[{"key":"sugars","name":"Sugars","unit":"g","amount":11},{"key":"caffeine","name":"Caffeine","unit":"mg","amount":32}]'::jsonb
 where substance = 'caffeine' and name = 'Energy drink' and serving = 330;

update public.food_entry_items i
   set kcal_100g = f.kcal_100g, carbs_100g = f.carbs_100g, micros_100 = f.micros
  from public.foods f
 where i.food_id = f.id
   and f.substance = 'caffeine' and f.name = 'Energy drink';

insert into public.foods
  (user_id, name, unit, kcal_100g, protein_100g, carbs_100g, fat_100g, micros,
   substance, serving, default_grams, kcal_auto)
select u.user_id, 'Energy drink, sugar-free', 'ml', 2, 0, 0.9, 0,
       '[{"key":"sugars","name":"Sugars","unit":"g","amount":0},{"key":"caffeine","name":"Caffeine","unit":"mg","amount":32}]'::jsonb,
       'caffeine', 500, 500, false
  from (select distinct user_id from public.foods where substance is not null) u
 where not exists (
   select 1 from public.foods x
    where x.user_id = u.user_id and x.name = 'Energy drink, sugar-free'
 );
