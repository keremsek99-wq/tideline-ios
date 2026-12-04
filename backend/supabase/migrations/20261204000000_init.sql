-- Tideline initial schema.
-- Public reference data (occupations, O*NET tasks, tide) is readable by anyone.
-- User data is written only by edge functions (service role) and read by its owner.

create extension if not exists pg_trgm;

-- Reference data ------------------------------------------------------------

create table public.occupations (
  soc_code text primary key,
  title text not null
);
create index occupations_title_trgm on public.occupations using gist (title gist_trgm_ops);

create table public.onet_tasks (
  task_id integer primary key,
  soc_code text not null references public.occupations (soc_code),
  task text not null,
  task_type text,
  beta real check (beta in (0, 0.5, 1)),
  automation_tier text check (automation_tier in ('T0', 'T1', 'T2', 'T3', 'T4')),
  -- Anthropic Economic Index share of observed usage; filled by the data pipeline.
  aei_share real
);
create index onet_tasks_soc on public.onet_tasks (soc_code);

-- One row per frontier measurement. The newest row is the current tide.
create table public.tide_configs (
  id bigint generated always as identity primary key,
  h50_hours real not null check (h50_hours > 0),
  measured_at date not null,
  reliability real not null default 0.25 check (reliability > 0 and reliability <= 1),
  source text not null,
  headline text,
  created_at timestamptz not null default now()
);

insert into public.tide_configs (h50_hours, measured_at, reliability, source, headline)
values (27, '2026-11-20', 0.25, 'METR capability update, 2026-11-20',
        'Frontier task horizon up to 27 h on verifiable tasks, doubling roughly every 110 days.');

-- User data (anonymous auth users) ------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  role text not null check (char_length(role) between 1 and 120),
  soc_code text references public.occupations (soc_code),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.user_tasks (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles (id) on delete cascade,
  position smallint not null,
  name text not null check (char_length(name) between 1 and 60),
  hours_per_week real not null check (hours_per_week >= 0 and hours_per_week <= 80),
  factors jsonb not null,
  onet_task_id integer references public.onet_tasks (task_id),
  elevation real not null check (elevation between 0 and 100),
  move_kind text not null check (move_kind in ('delegate', 'augment', 'prepare', 'climb', 'hold')),
  move_text text not null,
  created_at timestamptz not null default now()
);
create index user_tasks_profile on public.user_tasks (profile_id, position);

create table public.push_tokens (
  profile_id uuid not null references public.profiles (id) on delete cascade,
  token text not null check (char_length(token) between 32 and 200),
  environment text not null check (environment in ('sandbox', 'production')),
  updated_at timestamptz not null default now(),
  primary key (profile_id, token)
);

create table public.scan_events (
  id bigint generated always as identity primary key,
  profile_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now()
);
create index scan_events_recent on public.scan_events (profile_id, created_at desc);

-- Row level security ----------------------------------------------------------

alter table public.occupations enable row level security;
alter table public.onet_tasks enable row level security;
alter table public.tide_configs enable row level security;
alter table public.profiles enable row level security;
alter table public.user_tasks enable row level security;
alter table public.push_tokens enable row level security;
alter table public.scan_events enable row level security;

create policy "reference data is public" on public.occupations for select using (true);
create policy "reference data is public" on public.onet_tasks for select using (true);
create policy "tide is public" on public.tide_configs for select using (true);

create policy "own profile: read" on public.profiles for select using (id = auth.uid());
create policy "own profile: delete" on public.profiles for delete using (id = auth.uid());
create policy "own tasks: read" on public.user_tasks for select using (profile_id = auth.uid());
create policy "own push tokens: read" on public.push_tokens for select using (profile_id = auth.uid());
create policy "own push tokens: write" on public.push_tokens for insert with check (profile_id = auth.uid());
create policy "own push tokens: update" on public.push_tokens for update using (profile_id = auth.uid());
create policy "own push tokens: delete" on public.push_tokens for delete using (profile_id = auth.uid());
-- scan_events: no client policies; only the service role writes and reads it.

-- Occupation lookup used by the scan function -------------------------------------

create or replace function public.match_occupations(q text, k integer default 3)
returns table (soc_code text, title text, score real)
language sql stable
set search_path = public
as $$
  select o.soc_code, o.title, similarity(o.title, q) as score
  from public.occupations o
  order by o.title <-> q
  limit greatest(1, least(k, 10));
$$;
