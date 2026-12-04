-- Same week in, same island out: the scan function caches the model's scoring per
-- (prompt version, role, week). Holds no user id; only the edge function (service role) reads it.
-- Rows older than 30 days are ignored by the function and pruned by it on write.

create table if not exists public.scan_cache (
  key text primary key,
  tasks jsonb not null,
  created_at timestamptz not null default now()
);

create index if not exists scan_cache_created_at_idx on public.scan_cache (created_at);

alter table public.scan_cache enable row level security;
revoke all on public.scan_cache from anon, authenticated;
grant all on public.scan_cache to service_role;
