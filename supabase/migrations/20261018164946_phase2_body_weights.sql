-- Phase 2: body weight.
-- Same single-user pattern as Phase 1: user_id defaults to auth.uid() and
-- RLS restricts every row to its owner.

create table public.body_weights (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid()
                 references auth.users (id) on delete cascade,
  measured_at  timestamptz not null default now(),
  kg           numeric(5, 2) not null check (kg > 0 and kg < 500),
  source       text not null default 'manual'
                 check (source in ('manual', 'apple_health')),
  created_at   timestamptz not null default now()
);

-- Stable key for the Phase 4 Apple Health ingest (upsert on
-- source + time), so re-sending a batch is harmless.
create unique index body_weights_source_time_key
  on public.body_weights (user_id, source, measured_at);
create index body_weights_user_time_idx
  on public.body_weights (user_id, measured_at desc);

alter table public.body_weights enable row level security;

create policy "own rows" on public.body_weights
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
