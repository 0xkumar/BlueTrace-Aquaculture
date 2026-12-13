\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claim.sub','ed100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.remove_store_pl_record('ed700000-0000-0000-0000-000000000004',
 'ed200000-0000-0000-0000-000000000002',current_date,20000,0,0);
select pg_sleep(0.5);
commit;
