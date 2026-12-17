-- A sugar-free energy drink isn't a food (your request, 2026-10-23): a
-- caffeinated drink that is "energy-free" by the EU's rule (≤ 4 kcal/100 ml,
-- Regulation (EC) No 1924/2006, Annex) becomes calorie-free caffeine on the
-- intake log, one can per tap, its label nutrients kept (they still count
-- in Food's micronutrients). Its logs move with it: same time, same id,
-- doses in cans. The food is hidden, not deleted. Runs once per food.

create temporary table energy_free on commit drop as
select f.id as food_id,
       f.user_id,
       f.name,
       coalesce(f.serving, f.default_grams, 100)::numeric as size,
       gen_random_uuid() as product_id,
       -- Per can: every non-zero label line except sugars (no calories here).
       coalesce((
         select jsonb_agg(jsonb_set(m, '{amount}', to_jsonb(round((m ->> 'amount')::numeric * coalesce(f.serving, f.default_grams, 100) / 100, 2))))
           from jsonb_array_elements(coalesce(f.micros, '[]'::jsonb)) as m
          where m ->> 'key' <> 'sugars' and (m ->> 'amount')::numeric > 0
       ), '[]'::jsonb) as content,
       (select round((m ->> 'amount')::numeric * coalesce(f.serving, f.default_grams, 100) / 100, 2)
          from jsonb_array_elements(coalesce(f.micros, '[]'::jsonb)) as m
         where m ->> 'key' = 'caffeine'
         limit 1) as caffeine_mg
  from public.foods f
 where f.substance = 'caffeine'
   and f.unit = 'ml'
   and f.kcal_100g <= 4
   and not f.archived;

insert into public.intake_products
  (id, user_id, substance, name, unit, default_dose, content, strength, strength_unit, position)
select product_id, user_id, 'caffeine', name, 'can', 1, content, caffeine_mg,
       case when caffeine_mg is null then null else 'mg' end, 2
  from energy_free;

-- Entries made only of the drink become intake logs (dose in cans).
create temporary table moved on commit drop as
select e.id, e.user_id, e.created_at, coalesce(e.eaten_at, e.created_at) as taken_at,
       x.product_id, x.name, x.content, x.caffeine_mg,
       sum(i.grams) / x.size as dose
  from public.food_entries e
  join public.food_entry_items i on i.entry_id = e.id
  join energy_free x on x.food_id = i.food_id
 where not exists (
   select 1 from public.food_entry_items o
    where o.entry_id = e.id and (o.food_id is null or o.food_id <> x.food_id)
 )
 group by e.id, e.user_id, e.created_at, e.eaten_at, x.product_id, x.name, x.content, x.caffeine_mg, x.size;

insert into public.intake_entries
  (id, user_id, substance, product_id, name, unit, dose, content, strength, strength_unit, taken_at, created_at)
select id, user_id, 'caffeine', product_id, name, 'can', round(dose, 2), content, caffeine_mg,
       case when caffeine_mg is null then null else 'mg' end, taken_at, created_at
  from moved
 where dose > 0;

delete from public.food_entries where id in (select id from moved where dose > 0);

update public.foods set archived = true where id in (select food_id from energy_free);
