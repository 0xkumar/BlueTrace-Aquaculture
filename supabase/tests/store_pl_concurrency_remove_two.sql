\set ON_ERROR_STOP on
select set_config('request.jwt.claim.sub','a7100000-0000-0000-0000-000000000001',false);
set role authenticated;
select public.save_store_pl_record('a7500000-0000-0000-0000-000000000003','a7200000-0000-0000-0000-000000000001',current_date,true,700,70,0,0,0);
