-- Settings → Appearance: the app's accent colour, picked by the user.
-- null = the default orange (#e8590c light, #ff6b1a dark). Stored as a
-- lower-case #rrggbb hex; the profile_history trigger keeps its changes.
alter table public.profile
  add column accent_color text
    check (accent_color ~ '^#[0-9a-f]{6}$');
