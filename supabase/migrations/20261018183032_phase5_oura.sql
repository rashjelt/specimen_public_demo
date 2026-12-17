-- Phase 5: Oura (API v2, OAuth2).

-- OAuth tokens: secrets, so RLS is on with NO policies — only the server's
-- service-role client can read or write them. Refresh tokens are single-use:
-- `refreshing_until` is a short lease claimed atomically before a refresh,
-- and the new pair is saved with a compare-and-swap on the old refresh token.
create table public.oura_tokens (
  user_id           uuid primary key references auth.users (id) on delete cascade,
  access_token      text not null,
  refresh_token     text not null,
  expires_at        timestamptz not null,
  scope             text,
  refreshing_until  timestamptz,
  updated_at        timestamptz not null default now()
);
alter table public.oura_tokens enable row level security;

-- Connection status the app may show (no secrets).
create table public.oura_connection (
  user_id       uuid primary key default auth.uid()
                  references auth.users (id) on delete cascade,
  connected_at  timestamptz not null default now(),
  last_sync_at  timestamptz,
  last_error    text
);
alter table public.oura_connection enable row level security;
create policy "read own" on public.oura_connection
  for select using (user_id = auth.uid());

-- One row per Oura day (a night's sleep belongs to the day you wake up).
create table public.oura_daily (
  user_id          uuid not null default auth.uid()
                     references auth.users (id) on delete cascade,
  day              date not null,
  sleep_score      int,
  readiness_score  int,
  activity_score   int,
  steps            int,
  active_kcal      int,
  hrv_avg          int,          -- ms, main sleep period
  lowest_hr        int,          -- bpm, main sleep period
  avg_hr           numeric(5, 1),
  total_sleep_s    int,
  deep_s           int,
  rem_s            int,
  light_s          int,
  time_in_bed_s    int,
  efficiency       int,
  latency_s        int,
  bedtime_start    timestamptz,
  bedtime_end      timestamptz,
  temp_deviation   numeric(4, 2),
  raw              jsonb not null default '{}'::jsonb,
  synced_at        timestamptz not null default now(),
  primary key (user_id, day)
);
alter table public.oura_daily enable row level security;
create policy "read own" on public.oura_daily
  for select using (user_id = auth.uid());

-- Pending OAuth authorizations: random state → user + PKCE verifier.
-- Server-side (not a cookie) so the callback works even when iOS opens the
-- Oura consent page in a browser sheet with its own cookie jar. Service
-- role only; rows are deleted on use and expire after 10 minutes.
create table public.oura_oauth_states (
  state          text primary key,
  user_id        uuid not null references auth.users (id) on delete cascade,
  code_verifier  text not null,
  redirect_uri   text not null,
  created_at     timestamptz not null default now()
);
alter table public.oura_oauth_states enable row level security;
