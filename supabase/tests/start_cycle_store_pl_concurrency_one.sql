\set ON_ERROR_STOP on
select set_config('request.jwt.claim.sub','ac100000-0000-0000-0000-000000000001',false);
set role authenticated;
select public.start_pond_cycle('ac300000-0000-0000-0000-000000000001',
 'ac400000-0000-0000-0000-000000000001',80,current_date,date_trunc('month',current_date)::date,
 3,'Concurrent hatchery','VANNAMEI',null,true);
