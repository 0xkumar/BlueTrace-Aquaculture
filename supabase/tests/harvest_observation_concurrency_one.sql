\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
select set_config('request.jwt.claim.sub','f2100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.save_harvest_observation('f2300000-0000-0000-0000-000000000001',jsonb_build_object(
 'id','f2500000-0000-0000-0000-000000000001','harvest_date',current_date,'weight_kg',100,'count_per_kg',40,
 'price_per_kg',200,'is_partial',true,'buyer_name','Buyer','notes','Concurrent save'));
select pg_sleep(2);
commit;
