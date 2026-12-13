\set ON_ERROR_STOP on
select set_config('request.jwt.claim.sub','ac100000-0000-0000-0000-000000000001',false);
set role authenticated;
select public.save_store_pl_record('ac500000-0000-0000-0000-000000000003',
 'ac200000-0000-0000-0000-000000000002',current_date,true,80,0,0,0,0);
