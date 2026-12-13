\set ON_ERROR_STOP on
insert into auth.users(id,phone,raw_user_meta_data) values
('a7100000-0000-0000-0000-000000000001','+919700000166','{"full_name":"PL concurrent owner"}');
insert into public.farms(id,name,owner_user_id) values
('a7200000-0000-0000-0000-000000000001','PL concurrent farm','a7100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','a7100000-0000-0000-0000-000000000001',false);
set role authenticated;
select public.save_store_pl_record('a7500000-0000-0000-0000-000000000001','a7200000-0000-0000-0000-000000000001',current_date,false,1000,100,0.1,100,0);
