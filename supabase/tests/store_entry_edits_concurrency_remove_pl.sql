\set ON_ERROR_STOP on
begin;
select set_config('request.jwt.claim.sub','a1c10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.remove_store_pl_record('a1c80000-0000-0000-0000-000000000002','a1c20000-0000-0000-0000-000000000001',
 current_date,300,0.25,75);
commit;
