-- The project is created with "grant API access to new tables automatically" off,
-- so every table the API may touch is granted explicitly. Row level security still applies on top.

grant usage on schema public to anon, authenticated, service_role;

grant select on public.occupations, public.onet_tasks, public.tide_configs to anon, authenticated;

grant select, delete on public.profiles to authenticated;
grant select on public.user_tasks to authenticated;
grant select, insert, update, delete on public.push_tokens to authenticated;

grant all on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;
grant execute on function public.match_occupations(text, integer) to anon, authenticated, service_role;
