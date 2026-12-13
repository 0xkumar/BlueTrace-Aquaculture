\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
('b7100000-0000-0000-0000-000000000001','+919700000171','{"full_name":"Kumar"}'),
('b7100000-0000-0000-0000-000000000002','+919700000172','{"full_name":"Ravi","user_type":"MANAGER"}'),
('b7100000-0000-0000-0000-000000000003','+919700000173','{"full_name":"Other owner"}'),
('b7100000-0000-0000-0000-000000000004','+919700000174','{"full_name":"Read only manager","user_type":"MANAGER"}');
insert into public.farms(id,name,owner_user_id) values('b7200000-0000-0000-0000-000000000001','History farm','b7100000-0000-0000-0000-000000000001');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
('b7200000-0000-0000-0000-000000000001','b7100000-0000-0000-0000-000000000002','MANAGER','WRITE'),
('b7200000-0000-0000-0000-000000000001','b7100000-0000-0000-0000-000000000004','MANAGER','READ');
-- A current READ membership overrides any older claimed WRITE invitation.
insert into public.farm_invitations(farm_id,mobile,role,permission_level,status,invited_by,claimed_by,claimed_at) values
('b7200000-0000-0000-0000-000000000001','+919700000174','MANAGER','WRITE','CLAIMED','b7100000-0000-0000-0000-000000000001','b7100000-0000-0000-0000-000000000004',now()-interval '1 day');
select set_config('request.jwt.claim.sub','b7100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.add_inventory_purchase('b7500000-0000-0000-0000-000000000001','b7200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,8,'bags',25,'bags',1750) product \gset
select set_config('request.jwt.claim.sub','b7100000-0000-0000-0000-000000000002',true);
select public.add_inventory_purchase('b7500000-0000-0000-0000-000000000002','b7200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,80,'bags',25,'bags',1750);
select public.add_inventory_purchase('b7500000-0000-0000-0000-000000000002','b7200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,80,'bags',25,'bags',1750);
select pg_temp.assert_true(jsonb_array_length(public.get_store_stock_history('b7200000-0000-0000-0000-000000000001'))=2,'Duplicate retry adds one history entry');
select pg_temp.assert_true((public.get_store_stock_history('b7200000-0000-0000-0000-000000000001')->0->>'previous_quantity')::numeric=200,'Manager sees actual stock before addition');
select pg_temp.assert_true((public.get_store_stock_history('b7200000-0000-0000-0000-000000000001')->0->>'quantity')::numeric=2000,'Bags convert to kilograms');
select pg_temp.assert_true((public.get_store_stock_history('b7200000-0000-0000-0000-000000000001')->0->>'quantity_after')::numeric=2200,'200 plus 2000 equals 2200');
select pg_temp.assert_true(public.get_store_stock_history('b7200000-0000-0000-0000-000000000001')->0->>'actor_name'='Ravi','Actual actor captured');
select pg_temp.assert_true(public.get_store_stock_history('b7200000-0000-0000-0000-000000000001')->0->>'actor_role'='MANAGER','Manager role captured');
select pg_temp.assert_true(not (public.get_store_stock_history('b7200000-0000-0000-0000-000000000001')->0 ? 'total_cost'),'History does not expose financial fields');
select pg_temp.assert_true(public.get_store_access('b7200000-0000-0000-0000-000000000001')='{"can_add":true,"can_remove":false}'::jsonb,'Manager may add without gaining owner removal rights');
select set_config('request.jwt.claim.sub','b7100000-0000-0000-0000-000000000001',true);
select public.remove_inventory_stock('b7600000-0000-0000-0000-000000000001','b7200000-0000-0000-0000-000000000001',:'product',100,'kg');
select pg_temp.assert_true((select previous_quantity=200 and quantity_after=2200 and quantity=2000 from public.inventory_receipts where id='b7500000-0000-0000-0000-000000000002'),'Later stock removal does not mutate history');
-- Different bag sizes share the displayed product balance, while preserving package counts.
select public.add_inventory_purchase('b7500000-0000-0000-0000-000000000003','b7200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,10,'bags',10,'bags',700);
select pg_temp.assert_true((select previous_quantity=2100 and quantity_after=2200 from public.inventory_receipts where id='b7500000-0000-0000-0000-000000000003'),'Snapshots include same product across bag sizes');
reset role;
update public.profiles set full_name='Ravi renamed' where id='b7100000-0000-0000-0000-000000000002';
update public.farm_members set role='WORKER' where user_id='b7100000-0000-0000-0000-000000000002';
set local role authenticated;
select pg_temp.assert_true((select actor_name_snapshot='Ravi' and actor_role_snapshot='MANAGER' from public.inventory_receipts where id='b7500000-0000-0000-0000-000000000002'),'Name and role snapshots survive changes');
select set_config('request.jwt.claim.sub','b7100000-0000-0000-0000-000000000004',true);
select pg_temp.assert_true(jsonb_array_length(public.get_store_stock_history('b7200000-0000-0000-0000-000000000001',1,1))=1,'Read-only member can page quantity history');
do $$ begin
 begin perform public.add_inventory_purchase('b7500000-0000-0000-0000-000000000004','b7200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,1,'bags',25,'bags',1750); raise exception 'FAILED: Read-only manager wrote stock'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','b7100000-0000-0000-0000-000000000003',true);
do $$ begin
 begin perform public.get_store_stock_history('b7200000-0000-0000-0000-000000000001'); raise exception 'FAILED: Foreign farm history leaked'; exception when insufficient_privilege then null; end;
 begin perform public.add_inventory_purchase('b7500000-0000-0000-0000-000000000004','b7200000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',5,1,'bags',25,'bags',1750); raise exception 'FAILED: Foreign owner wrote stock'; exception when insufficient_privilege then null; end;
end $$;
rollback;
