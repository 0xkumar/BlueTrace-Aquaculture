\set ON_ERROR_STOP on
select set_config('request.jwt.claim.sub','ae100000-0000-0000-0000-000000000001',false);
set role authenticated;
select public.remove_store_pl_record('ae500000-0000-0000-0000-000000000011',
 'ae200000-0000-0000-0000-000000000003',current_date,600,0.8,480);
