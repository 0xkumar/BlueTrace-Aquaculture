\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claim.sub','a1c10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.edit_store_pl_record('a1c60000-0000-0000-0000-000000000005','a1c20000-0000-0000-0000-000000000001',
 'a1c80000-0000-0000-0000-000000000001',current_date,160,40,null,null,null,0);
select pg_sleep(2);
commit;
