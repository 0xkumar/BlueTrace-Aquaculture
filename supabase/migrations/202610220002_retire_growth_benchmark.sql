-- Retire the former species/DOC reference chart. Pond growth is now supplied
-- exclusively by the existing DOC/density and sampling Pond Insights protocol.
-- Keep old chart rows and captured comparisons as archived history; never
-- delete or rewrite the farmer's measured count samples or metric snapshots.
begin;

drop trigger if exists count_sample_capture_growth on public.count_samples;
drop function if exists public.capture_pond_growth_observation();

update public.growth_benchmarks set active=false where active;

comment on table public.growth_benchmarks is
  'Archived reference charts. Retired from pond growth calculations; use the Pond Insights DOC/density and sampling protocol.';
comment on table public.growth_benchmark_days is
  'Archived daily reference weights retained for historical comparison records only.';
comment on table public.pond_growth_observations is
  'Archived benchmark comparisons. New sampling records are evaluated by Pond Insights, without benchmark comparisons.';

notify pgrst,'reload schema';
commit;
