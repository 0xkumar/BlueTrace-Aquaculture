\set ON_ERROR_STOP on
begin;
set local timezone='Asia/Kolkata';
create function pg_temp.assert_retired(value boolean,label text) returns void
language plpgsql as $$ begin
  if value is distinct from true then raise exception 'FAILED: %',label; end if;
end $$;

select pg_temp.assert_retired(not exists(
  select 1 from pg_trigger where tgrelid='public.count_samples'::regclass
    and tgname='count_sample_capture_growth' and not tgisinternal),
  'Sampling no longer runs the benchmark capture trigger');
select pg_temp.assert_retired(to_regprocedure('public.capture_pond_growth_observation()') is null,
  'Retired benchmark calculation function is removed');
select pg_temp.assert_retired(not exists(select 1 from public.growth_benchmarks where active),
  'No reference benchmark remains active');
select pg_temp.assert_retired((select
  e.benchmark_count=(select count(*) from public.growth_benchmarks) and
  e.benchmark_day_count=(select count(*) from public.growth_benchmark_days) and
  e.observation_count=(select count(*) from public.pond_growth_observations)
  from growth_retirement_test.expected e),
  'Retirement keeps all old reference rows and captured comparisons');
select pg_temp.assert_retired((select to_jsonb(o)=e.archived_observation
  from public.pond_growth_observations o cross join growth_retirement_test.expected e
  where o.pond_id='eb300000-0000-0000-0000-000000000045'
    and o.observation_date=current_date-1),
  'Archived comparison is byte-for-byte unchanged');
select pg_temp.assert_retired((select count_value=50 from public.count_samples
  where id='eb600000-0000-0000-0000-000000000001'),
  'Original measured sampling record is preserved');

select set_config('request.jwt.claim.sub','eb100000-0000-0000-0000-000000000001',true);
set local role authenticated;

-- Correcting a real sample still updates the operational protocol, without
-- recalculating its now-archived reference comparison.
update public.count_samples set count_value=40
 where id='eb600000-0000-0000-0000-000000000001';
select pg_temp.assert_retired((select
  (calculation_payload_json->>'average_body_weight_g')::numeric=25 and
  calculation_payload_json->>'method'='YESTERDAY_FEED'
  from public.get_pond_operational_metrics('eb300000-0000-0000-0000-000000000045')),
  'Corrected count still drives Pond Insights weight at DOC45');
select pg_temp.assert_retired((select to_jsonb(o)=e.archived_observation
  from public.pond_growth_observations o cross join growth_retirement_test.expected e
  where o.pond_id='eb300000-0000-0000-0000-000000000045'
    and o.observation_date=current_date-1),
  'Correcting sampling does not mutate an archived benchmark comparison');

insert into public.count_samples(pond_id,sample_date,count_value,entered_by) values
 ('eb300000-0000-0000-0000-000000000045',current_date,80,auth.uid()),
 ('eb300000-0000-0000-0000-000000000020',current_date,2,auth.uid());
select pg_temp.assert_retired((select
  (calculation_payload_json->>'average_body_weight_g')::numeric=12.5 and
  calculation_payload_json->>'method'='YESTERDAY_FEED' and estimated_biomass_kg>0
  from public.get_pond_operational_metrics('eb300000-0000-0000-0000-000000000045')),
  'New sampling records still produce current count/feed-based metrics');
select pg_temp.assert_retired((select
  abs((m.calculation_payload_json->>'average_body_weight_g')::numeric-
      public.pond_insights_weight((95000/p.area_square_meters)::numeric,20))<0.00000001 and
  m.calculation_payload_json->>'method'='DENSITY_DOC' and
  m.estimated_population=95000 and m.estimated_survival_percent=95
  from public.get_pond_operational_metrics('eb300000-0000-0000-0000-000000000020') m
  cross join public.ponds p where p.id='eb300000-0000-0000-0000-000000000020'),
  'Early pond growth continues to use supplied density/DOC protocol');

reset role;
select pg_temp.assert_retired((select
  e.observation_count=(select count(*) from public.pond_growth_observations)
  from growth_retirement_test.expected e),
  'New and edited samples create no additional benchmark comparisons');
select pg_temp.assert_retired((select count(*)=3 from public.count_samples
  where pond_id in('eb300000-0000-0000-0000-000000000020',
                  'eb300000-0000-0000-0000-000000000045')),
  'Real count samples remain independently stored');

select set_config('request.jwt.claim.sub','eb100000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ begin
  begin
    perform * from public.get_pond_operational_metrics('eb300000-0000-0000-0000-000000000045');
    raise exception 'Foreign pond metrics became readable';
  exception when insufficient_privilege then null; end;
end $$;
rollback;
