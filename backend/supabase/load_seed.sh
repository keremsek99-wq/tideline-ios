#!/usr/bin/env bash
# Loads (or refreshes) the O*NET reference data in a Supabase Postgres database.
# Upserts through staging tables, so user rows that reference occupations or tasks are untouched.
# Usage: DATABASE_URL=postgres://... backend/supabase/load_seed.sh
set -euo pipefail
cd "$(dirname "$0")"
: "${DATABASE_URL:?set DATABASE_URL to the project's connection string}"

psql "$DATABASE_URL" -v ON_ERROR_STOP=1 <<'SQL'
begin;
create temp table stage_occupations (soc_code text, title text) on commit drop;
create temp table stage_tasks (task_id integer, soc_code text, task text, task_type text, beta real, automation_tier text) on commit drop;
\copy stage_occupations from 'seed/occupations.csv' with (format csv, header true)
\copy stage_tasks from 'seed/onet_tasks.csv' with (format csv, header true, null '')

insert into public.occupations (soc_code, title)
select soc_code, title from stage_occupations
on conflict (soc_code) do update set title = excluded.title;

insert into public.onet_tasks (task_id, soc_code, task, task_type, beta, automation_tier)
select task_id, soc_code, task, nullif(task_type, ''), beta, nullif(automation_tier, '') from stage_tasks
on conflict (task_id) do update set
  soc_code = excluded.soc_code, task = excluded.task, task_type = excluded.task_type,
  beta = excluded.beta, automation_tier = excluded.automation_tier;
commit;
select (select count(*) from public.occupations) as occupations, (select count(*) from public.onet_tasks) as tasks;
SQL
