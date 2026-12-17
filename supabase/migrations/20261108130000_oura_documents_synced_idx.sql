-- Performance phase (2026-11-08): the open app's Oura sync asks every
-- minute when every record was last saved (latest oura_documents.synced_at).
-- oura_documents is the one large table (thousands of rows, ~11 MB); without
-- an index that read scans it. No other table needs one at this size.
create index if not exists oura_documents_synced_idx
  on public.oura_documents (user_id, synced_at desc);
