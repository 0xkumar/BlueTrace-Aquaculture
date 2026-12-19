\set ON_ERROR_STOP on
begin;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('de010000-0000-0000-0000-000000000001','+919700009904','{"full_name":"Nursery concurrency owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('de020000-0000-0000-0000-000000000001','Nursery concurrency farm','de010000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','de010000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id',('de030000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid,
 'farm_id','de020000-0000-0000-0000-000000000001','name','Concurrent pond '||n,
 'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null)
 from generate_series(1,3) n;
select public.start_pond_cycle('de030000-0000-0000-0000-000000000001','de040000-0000-0000-0000-000000000001',500000,
 current_date-25,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',0,false);
select public.save_other_expense_inputs('de030000-0000-0000-0000-000000000001','de040000-0000-0000-0000-000000000001',current_date,
 '[{"id":"de060000-0000-0000-0000-000000000001","type":"Electricity","amount":100}]');
select public.shift_nursery_crop_with_measurements('de050000-0000-0000-0000-000000000001',
 'de030000-0000-0000-0000-000000000001','de030000-0000-0000-0000-000000000002',100000,current_date,250,2.5,'g');
commit;
