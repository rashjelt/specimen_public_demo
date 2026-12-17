-- Caffeine-free night (batch D, 2026-11-11): how much caffeine may still be
-- in the body at sleep onset for a night to count as caffeine-free, and
-- from how much it counts as a caffeine night, in Insights → Substances
-- and sleep. Three levels (your choice): conservative under 25 / from
-- 50 mg, normal (the default) under 50 / from 75, liberal under 75 / from
-- 100. Settings → Substances, under Show Caffeine.

alter table public.profile
  add column caffeine_free_level text not null default 'normal'
    check (caffeine_free_level in ('conservative', 'normal', 'liberal'));
