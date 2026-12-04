-- Atlas: the typical week of every O*NET occupation as an island.
-- occupation_islands holds the model's task list per occupation (public reference data, no user link).
-- atlas_events counts new builds per user for the daily cap; only the edge function reads or writes it.

create table if not exists public.occupation_islands (
  soc_code text primary key references public.occupations (soc_code) on delete cascade,
  tasks jsonb not null,
  prompt_id text not null,
  created_at timestamptz not null default now()
);

alter table public.occupation_islands enable row level security;
drop policy if exists "occupation islands are public" on public.occupation_islands;
create policy "occupation islands are public" on public.occupation_islands for select using (true);
grant select on public.occupation_islands to anon, authenticated;
grant all on public.occupation_islands to service_role;

create table if not exists public.atlas_events (
  id bigint generated always as identity primary key,
  user_id uuid not null,
  created_at timestamptz not null default now()
);
create index if not exists atlas_events_user_time on public.atlas_events (user_id, created_at);

alter table public.atlas_events enable row level security;
revoke all on public.atlas_events from anon, authenticated;
grant all on public.atlas_events to service_role;
