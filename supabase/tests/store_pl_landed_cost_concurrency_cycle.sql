\set ON_ERROR_STOP on
select set_config('request.jwt.claim.sub','ae100000-0000-0000-0000-000000000001',false);
set role authenticated;
select public.start_pond_cycle('ae300000-0000-0000-0000-000000000001',
 'ae400000-0000-0000-0000-000000000001',600,current_date,date_trunc('month',current_date)::date,
 1,'Concurrent PL Cost Hatchery','VANNAMEI',null,true);
