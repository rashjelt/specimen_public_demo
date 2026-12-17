-- Phase 6: progress photos.
-- Images live in a PRIVATE Storage bucket under "<user id>/…"; the app only
-- ever shows them through short-lived signed URLs. Rows here index them.

create table public.progress_photos (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid()
                 references auth.users (id) on delete cascade,
  taken_at     timestamptz not null default now(),
  day          date not null,              -- calendar day in the app time zone
  pose         text not null,
  path         text not null unique,       -- full image (≤ 1600 px, JPEG)
  thumb_path   text not null unique,       -- grid thumbnail (≤ 360 px)
  width        int not null check (width > 0),
  height       int not null check (height > 0),
  created_at   timestamptz not null default now()
);
create index progress_photos_user_pose_day_idx
  on public.progress_photos (user_id, pose, day desc);

alter table public.progress_photos enable row level security;
create policy "own rows" on public.progress_photos
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Poses and the weekly reminder (one row per user).
create table public.photo_settings (
  user_id          uuid primary key default auth.uid()
                     references auth.users (id) on delete cascade,
  poses            text[] not null default array['front', 'side', 'face_front', 'face_side'],
  reminder_weekday int not null default 7 check (reminder_weekday between 1 and 7), -- ISO: 1 = Mon … 7 = Sun
  reminder_time    text not null default '08:00' check (reminder_time ~ '^[0-2][0-9]:[0-5][0-9]$'),
  updated_at       timestamptz not null default now()
);
alter table public.photo_settings enable row level security;
create policy "own rows" on public.photo_settings
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Private bucket: JPEG only, 5 MB cap (client resizes to ~0.3–0.8 MB).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('progress-photos', 'progress-photos', false, 5242880, array['image/jpeg'])
on conflict (id) do nothing;

-- Each user may only touch objects in their own "<user id>/" folder.
create policy "progress photos: read own" on storage.objects
  for select to authenticated
  using (bucket_id = 'progress-photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "progress photos: upload own" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'progress-photos' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "progress photos: delete own" on storage.objects
  for delete to authenticated
  using (bucket_id = 'progress-photos' and (storage.foldername(name))[1] = auth.uid()::text);
