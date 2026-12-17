-- Phase 15: your caffeine half-life as fitted from your nights (Insights →
-- Substances and sleep), so the Substances line "low enough for sleep"
-- uses it. Null = not enough nights yet: the 4 h average applies. Written
-- by the app, not a setting (no Profile option, your call 2026-10-23).
alter table public.profile
  add column caffeine_half_life_h numeric(3, 1)
    check (caffeine_half_life_h between 1 and 12),
  add column caffeine_half_life_at timestamptz;
