-- Per-occupation (hours, elevation) pairs, written when an island is served. Elevation does not depend on
-- the tide, so rankings are recomputed against the current tide from these on every list call.
alter table public.occupation_islands add column if not exists pairs jsonb;
