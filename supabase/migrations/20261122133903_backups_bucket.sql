-- The cloud backup (docs/local-first-plan.md step 2): a private bucket with,
-- per account, one database file sealed on the phone ("<user id>/backup")
-- and the hidden copy from before the last app update
-- ("<user id>/before-update"). The server can't open either; it sees only
-- their size and time. Photos never come here.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('backups', 'backups', false, 52428800, array['application/octet-stream'])
on conflict (id) do nothing;

-- Own folder only. Unlike progress-photos, an update policy: each backup
-- is uploaded over the one file (upsert needs read, upload and update),
-- and the hidden copy is replaced by remove, then Storage's copy.
create policy "backups: read own" on storage.objects
  for select to authenticated
  using (bucket_id = 'backups' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "backups: upload own" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'backups' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "backups: update own" on storage.objects
  for update to authenticated
  using (bucket_id = 'backups' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'backups' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "backups: delete own" on storage.objects
  for delete to authenticated
  using (bucket_id = 'backups' and (storage.foldername(name))[1] = auth.uid()::text);
