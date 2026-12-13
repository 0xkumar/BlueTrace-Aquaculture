\set ON_ERROR_STOP on
-- These are real 1.5.97 ledger rows saved before carrying-cost support exists.
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ae100000-0000-0000-0000-000000000001','+919700000311','{"full_name":"PL historical cost owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('ae200000-0000-0000-0000-000000000001','Historical PL cost farm','ae100000-0000-0000-0000-000000000001'),
 ('ae200000-0000-0000-0000-000000000002','Historical removal cost farm','ae100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','ae100000-0000-0000-0000-000000000001',false);
set role authenticated;
select public.save_store_pl_record('ae500000-0000-0000-0000-000000000001',
 'ae200000-0000-0000-0000-000000000001',current_date,false,200000,50000,0.35,75000,25000);
select public.save_store_pl_record('ae500000-0000-0000-0000-000000000002',
 'ae200000-0000-0000-0000-000000000002',current_date,false,80,20,0.01,1,0);
-- Removal's entered value is not the stock's carrying value.
select public.save_store_pl_record('ae500000-0000-0000-0000-000000000003',
 'ae200000-0000-0000-0000-000000000002',current_date,true,40,10,99,4950,100);
