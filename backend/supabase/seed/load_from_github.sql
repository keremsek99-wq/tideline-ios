-- One-off seed load from the SQL editor (no database password needed).
-- Pulls the O*NET reference data from this repo's public seed files and upserts it.
create extension if not exists http with schema extensions;

insert into public.occupations (soc_code, title)
select r.soc_code, r.title
from jsonb_to_recordset((
  select content::jsonb from extensions.http_get(
    'https://raw.githubusercontent.com/keremsek99-wq/tideline-ios/main/backend/supabase/seed/occupations.json')
)) as r(soc_code text, title text)
on conflict (soc_code) do update set title = excluded.title;

insert into public.onet_tasks (task_id, soc_code, task, task_type, beta, automation_tier)
select r.task_id, r.soc_code, r.task, r.task_type, r.beta, r.automation_tier
from jsonb_to_recordset((
  select content::jsonb from extensions.http_get(
    'https://raw.githubusercontent.com/keremsek99-wq/tideline-ios/main/backend/supabase/seed/onet_tasks.json')
)) as r(task_id integer, soc_code text, task text, task_type text, beta real, automation_tier text)
on conflict (task_id) do update set
  soc_code = excluded.soc_code, task = excluded.task, task_type = excluded.task_type,
  beta = excluded.beta, automation_tier = excluded.automation_tier;

select (select count(*) from public.occupations) as occupations, (select count(*) from public.onet_tasks) as tasks;
