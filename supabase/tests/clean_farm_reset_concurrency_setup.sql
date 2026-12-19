\set ON_ERROR_STOP on
begin;
insert into auth.users(id,phone,raw_user_meta_data) values ('ad120000-0000-0000-0000-000000000001','+919700006921','{"full_name":"Concurrent reset owner"}');
insert into public.farms(id,name,owner_user_id) values ('ad220000-0000-0000-0000-000000000001','Concurrent reset farm','ad120000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','ad120000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','ad320000-0000-0000-0000-000000000001','farm_id','ad220000-0000-0000-0000-000000000001','name','Concurrent pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
commit;
