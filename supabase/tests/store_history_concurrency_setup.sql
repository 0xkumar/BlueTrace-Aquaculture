\set ON_ERROR_STOP on
begin;
insert into auth.users(id,phone,raw_user_meta_data) values
('b8100000-0000-0000-0000-000000000001','+919700000181','{"full_name":"History race owner"}'),
('b8100000-0000-0000-0000-000000000002','+919700000182','{"full_name":"History race manager","user_type":"MANAGER"}');
insert into public.farms(id,name,owner_user_id) values('b8200000-0000-0000-0000-000000000001','History race farm','b8100000-0000-0000-0000-000000000001');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values('b8200000-0000-0000-0000-000000000001','b8100000-0000-0000-0000-000000000002','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','b8100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.add_inventory_purchase('b8500000-0000-0000-0000-000000000001','b8200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,8,'bags',25,'bags',1750);
commit;
