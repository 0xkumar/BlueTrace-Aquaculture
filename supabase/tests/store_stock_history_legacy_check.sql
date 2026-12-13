\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
('b9100000-0000-0000-0000-000000000001','+919700000191','{"full_name":"Legacy owner"}'),
('b9100000-0000-0000-0000-000000000002','+919700000192','{"full_name":"Legacy Ravi","user_type":"MANAGER"}'),
('b9100000-0000-0000-0000-000000000003','+919700000193','{"full_name":"Legacy read manager","user_type":"MANAGER"}'),
('b9100000-0000-0000-0000-000000000004','+919700000194','{"full_name":"Unconfirmed manager","user_type":"MANAGER"}');
insert into public.farms(id,name,owner_user_id) values
('b9200000-0000-0000-0000-000000000001','Legacy history farm','b9100000-0000-0000-0000-000000000001');
insert into public.farm_members(farm_id,user_id,role) values
('b9200000-0000-0000-0000-000000000001','b9100000-0000-0000-0000-000000000002','MANAGER'),
('b9200000-0000-0000-0000-000000000001','b9100000-0000-0000-0000-000000000003','MANAGER'),
('b9200000-0000-0000-0000-000000000001','b9100000-0000-0000-0000-000000000004','MANAGER');
insert into public.farm_invitations(farm_id,mobile,role,permission_level,status,invited_by,claimed_by,claimed_at) values
('b9200000-0000-0000-0000-000000000001','+919700000192','MANAGER','WRITE','CLAIMED','b9100000-0000-0000-0000-000000000001','b9100000-0000-0000-0000-000000000002',now()),
-- The newest claimed permission must win over an older WRITE invitation.
('b9200000-0000-0000-0000-000000000001','+919700000193','MANAGER','WRITE','CLAIMED','b9100000-0000-0000-0000-000000000001','b9100000-0000-0000-0000-000000000003',now()-interval '2 days'),
('b9200000-0000-0000-0000-000000000001','+919700000193','MANAGER','READ','CLAIMED','b9100000-0000-0000-0000-000000000001','b9100000-0000-0000-0000-000000000003',now()-interval '1 day'),
-- An unclaimed WRITE invitation grants no Store write access.
('b9200000-0000-0000-0000-000000000001','+919700000194','MANAGER','WRITE','PENDING','b9100000-0000-0000-0000-000000000001',null,null);
select set_config('request.jwt.claim.sub','b9100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select pg_temp.assert_true(public.get_store_access('b9200000-0000-0000-0000-000000000001')='{"can_add":true,"can_remove":true}'::jsonb,'Legacy owner keeps add/remove rights');
select public.add_inventory_purchase('b9500000-0000-0000-0000-000000000001','b9200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,8,'bags',25,'bags',1750);
select set_config('request.jwt.claim.sub','b9100000-0000-0000-0000-000000000002',true);
select pg_temp.assert_true(public.get_store_access('b9200000-0000-0000-0000-000000000001')='{"can_add":true,"can_remove":false}'::jsonb,'Claimed WRITE manager can add on legacy schema');
select public.add_inventory_purchase('b9500000-0000-0000-0000-000000000002','b9200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,80,'bags',25,'bags',1750);
select pg_temp.assert_true((public.get_store_stock_history('b9200000-0000-0000-0000-000000000001')->0->>'previous_quantity')::numeric=200,'Legacy previous quantity is 200 kg');
select pg_temp.assert_true((public.get_store_stock_history('b9200000-0000-0000-0000-000000000001')->0->>'quantity_after')::numeric=2200,'Legacy resulting quantity is 2200 kg');
select pg_temp.assert_true(public.get_store_stock_history('b9200000-0000-0000-0000-000000000001')->0->>'actor_name'='Legacy Ravi','Legacy actual actor saved');
select set_config('request.jwt.claim.sub','b9100000-0000-0000-0000-000000000003',true);
select pg_temp.assert_true(public.get_store_access('b9200000-0000-0000-0000-000000000001')='{"can_add":false,"can_remove":false}'::jsonb,'Newest READ invitation stays read only');
select pg_temp.assert_true(jsonb_array_length(public.get_store_stock_history('b9200000-0000-0000-0000-000000000001'))=2,'Legacy READ manager can see quantity history');
do $$ begin
 begin perform public.add_inventory_purchase('b9500000-0000-0000-0000-000000000003','b9200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,1,'bags',25,'bags',1750); raise exception 'FAILED: legacy READ manager added stock'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','b9100000-0000-0000-0000-000000000004',true);
select pg_temp.assert_true(not public.can_add_store_stock('b9200000-0000-0000-0000-000000000001'),'Unconfirmed legacy permission does not grant writes');
rollback;
