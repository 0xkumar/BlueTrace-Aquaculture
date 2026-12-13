\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
select set_config('request.jwt.claim.sub','f2100000-0000-0000-0000-000000000001',true);
set local role authenticated;
insert into public.pond_harvest_records(id,pond_id,harvest_date,is_partial,weight_kg,count_per_kg,price_per_kg,total_price,buyer_name,notes,entered_by)
 values('f2500000-0000-0000-0000-000000000002','f2300000-0000-0000-0000-000000000001',current_date,true,100,40,200,20000,'Buyer','Older client',auth.uid());
select pg_sleep(2);
commit;
