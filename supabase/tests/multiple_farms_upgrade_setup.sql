\set ON_ERROR_STOP on
insert into auth.users(id,raw_user_meta_data) values ('bf100000-0000-0000-0000-000000000001','{"full_name":"Legacy blocks owner"}');
insert into public.farms(id,name,owner_user_id,created_at) values
 ('bf200000-0000-0000-0000-000000000001','Legacy farm A','bf100000-0000-0000-0000-000000000001',now()-interval '1 day'),
 ('bf200000-0000-0000-0000-000000000002','Legacy farm B','bf100000-0000-0000-0000-000000000001',now());
select set_config('request.jwt.claim.sub','bf100000-0000-0000-0000-000000000001',false);
select public.create_pond_with_initial_costs(jsonb_build_object('id','bf300000-0000-0000-0000-000000000001','farm_id','bf200000-0000-0000-0000-000000000001','name','A pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.create_pond_with_initial_costs(jsonb_build_object('id','bf300000-0000-0000-0000-000000000002','farm_id','bf200000-0000-0000-0000-000000000002','name','B pond','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
insert into public.pond_blocks(id,user_id,name) values
 ('bf400000-0000-0000-0000-000000000001','bf100000-0000-0000-0000-000000000001','Mixed legacy block'),
 ('bf400000-0000-0000-0000-000000000002','bf100000-0000-0000-0000-000000000001','Empty legacy block');
insert into public.pond_block_members(user_id,block_id,pond_id) values
 ('bf100000-0000-0000-0000-000000000001','bf400000-0000-0000-0000-000000000001','bf300000-0000-0000-0000-000000000001'),
 ('bf100000-0000-0000-0000-000000000001','bf400000-0000-0000-0000-000000000001','bf300000-0000-0000-0000-000000000002');
