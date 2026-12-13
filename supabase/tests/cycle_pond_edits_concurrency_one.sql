\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.edit_running_pond_cycle('ed300000-0000-0000-0000-000000000001',
 'ed400000-0000-0000-0000-000000000001','ed700000-0000-0000-0000-000000000001',120000,
 current_date,date_trunc('month',current_date)::date,2,'Concurrent hatchery','VANNAMEI',null);
select pg_sleep(0.5);
commit;
