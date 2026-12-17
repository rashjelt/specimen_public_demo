-- Caffeine half-life (2026-11-11, your choice): which half-life keho uses
-- for the caffeine still in the body (at sleep onset, "mostly cleared"):
-- 'nights' = the one fitted from your nights (caffeine_half_life_h, kept
-- when Insights fits it; 4 h until then), 'average' = always 4 h, 'own' =
-- your own number. Settings → Substances, under Show Caffeine. Your own
-- number is kept as typed (no scale), 1–24 h.

alter table public.profile
  add column caffeine_half_life_source text not null default 'nights'
    check (caffeine_half_life_source in ('nights', 'average', 'own')),
  add column caffeine_half_life_own_h numeric
    check (caffeine_half_life_own_h is null or (caffeine_half_life_own_h >= 1 and caffeine_half_life_own_h <= 24));
