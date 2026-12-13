\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_reprice(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a3e10000-0000-0000-0000-000000000001','+919700007781','{"full_name":"Mixed receipt owner"}'),
 ('a3e10000-0000-0000-0000-000000000002','+919700007782','{"full_name":"Mixed receipt manager","user_type":"MANAGER"}');
insert into public.farms(id,name,owner_user_id) values
 ('a3e20000-0000-0000-0000-000000000001','Mixed receipt farm','a3e10000-0000-0000-0000-000000000001');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('a3e20000-0000-0000-0000-000000000001','a3e10000-0000-0000-0000-000000000002','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','a3e10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','a3e30000-0000-0000-0000-000000000001',
 'farm_id','a3e20000-0000-0000-0000-000000000001','name','Mixed receipt pond','species','VANNAMEI',
 'area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.create_pond_cycle('a3e30000-0000-0000-0000-000000000001','a3e40000-0000-0000-0000-000000000001',
 1000,current_date-20,date_trunc('month',current_date)::date,2,'Test','VANNAMEI',0);
select public.add_inventory_purchase('a3e50000-0000-0000-0000-000000000001','a3e20000-0000-0000-0000-000000000001',
 'Feed','CP','CP',2,2,'bags',25,'bags',250) feed \gset
select public.add_inventory_purchase('a3e50000-0000-0000-0000-000000000002','a3e20000-0000-0000-0000-000000000001',
 'Feed','CP','CP',2,2,'bags',25,'bags',500);
select public.save_inventory_feed_record('a3e30000-0000-0000-0000-000000000001',current_date-5,null,
 array[10,20,0,0]::numeric[],60,'08:00','',:'feed');
select public.remove_inventory_stock('a3e60000-0000-0000-0000-000000000001','a3e20000-0000-0000-0000-000000000001',:'feed',10,'kg');
select public.edit_inventory_purchase('a3e70000-0000-0000-0000-000000000001','a3e20000-0000-0000-0000-000000000001',
 'a3e50000-0000-0000-0000-000000000001',50,'kg',1000,current_date,0);
select pg_temp.check_reprice((select cost=1200 from public.inventory_usage where product_id=:'feed'),
 'Mixed-lot usage changes only the corrected lot rate');
reset role;
select pg_temp.check_reprice((select sum(cost_snapshot)=1200 and min(unit_price_snapshot)=20
 from public.pond_feed_entries where pond_id='a3e30000-0000-0000-0000-000000000001'),
 'Feed sessions sum to revised allocation cost');
select pg_temp.check_reprice((select array_agg(cost_snapshot order by session_number)=array[200,400,600]::numeric[]
 from public.pond_feed_entries where pond_id='a3e30000-0000-0000-0000-000000000001'),
 'Feed session costs keep cumulative paise rounding');
set local role authenticated;
select public.edit_inventory_purchase('a3e70000-0000-0000-0000-000000000002','a3e20000-0000-0000-0000-000000000001',
 'a3e50000-0000-0000-0000-000000000002',50,'kg',500,current_date,0);
select pg_temp.check_reprice((select cost=1100 from public.inventory_usage where product_id=:'feed'),
 'Correcting another consumed lot reprices only its share');
select pg_temp.check_reprice((select cost=100 from public.inventory_removals where id='a3e60000-0000-0000-0000-000000000001'),
 'Past removal cost follows corrected purchase rate');
select pg_temp.check_reprice((select (r->>'remaining_value')::numeric=300 from jsonb_array_elements(public.get_inventory_stock('a3e20000-0000-0000-0000-000000000001')) r
 where r->>'id'=:'feed'),'Remaining stock uses corrected rate');
select pg_temp.check_reprice((select total_expenditure=1100 from public.get_pond_cycle_financials('a3e30000-0000-0000-0000-000000000001')),
 'Pond expenditure uses corrected historical mixed-lot cost');
do $$ begin
 begin perform public.edit_inventory_purchase(gen_random_uuid(),'a3e20000-0000-0000-0000-000000000001',
  'a3e50000-0000-0000-0000-000000000001',2,'bags',500,current_date,1,
  '{"category":"Feed","brand":"CP","feed_code":"7702","package_weight":25,"package_unit":"bags"}'::jsonb);
 raise exception 'FAILED: consumed receipt identity changed'; exception when sqlstate '22023' then null; end;
end $$;
-- An unused receipt can move among canonical identities and package weights.
select public.add_inventory_purchase('a3e50000-0000-0000-0000-000000000003','a3e20000-0000-0000-0000-000000000001',
 'Other','Original unused',null,null,10,'kg',null,null,100);
select public.add_inventory_purchase('a3e50000-0000-0000-0000-000000000004','a3e20000-0000-0000-0000-000000000001',
 'Other','Original unused',null,null,5,'kg',null,null,50);
select public.add_inventory_purchase('a3e50000-0000-0000-0000-000000000005','a3e20000-0000-0000-0000-000000000001',
 'Other','Existing target',null,null,3,'kg',null,null,60);
select public.edit_inventory_purchase('a3e70000-0000-0000-0000-000000000003','a3e20000-0000-0000-0000-000000000001',
 'a3e50000-0000-0000-0000-000000000003',2,'bags',500,current_date,0,
 '{"category":"Feed","brand":"CP","feed_code":"7702","package_weight":25,"package_unit":"bags"}'::jsonb);
select pg_temp.check_reprice((select p.category='Feed' and p.brand='CP' and p.feed_code='7702' and r.quantity=50 and r.remaining=50
 and r.previous_quantity=0 and r.quantity_after=50 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
 where r.id='a3e50000-0000-0000-0000-000000000003'),'Unused category brand code and package conversion correct');
select pg_temp.check_reprice((select previous_quantity=0 and quantity_after=5 from public.inventory_receipts
 where id='a3e50000-0000-0000-0000-000000000004'),'Moving identity removes its quantity from later source snapshots');
select public.edit_inventory_purchase('a3e70000-0000-0000-0000-000000000004','a3e20000-0000-0000-0000-000000000001',
 'a3e50000-0000-0000-0000-000000000003',2,'packets',100,current_date,1,
 '{"category":"Minerals","name":"Corrected mineral","package_weight":0.5,"package_unit":"packets"}'::jsonb);
select pg_temp.check_reprice((select p.category='Minerals' and p.package_weight=0.5 and r.quantity=1 and r.remaining=1
 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
 where r.id='a3e50000-0000-0000-0000-000000000003'),'Unused package weight change recalculates base quantity');
select public.edit_inventory_purchase('a3e70000-0000-0000-0000-000000000005','a3e20000-0000-0000-0000-000000000001',
 'a3e50000-0000-0000-0000-000000000003',4,'kg',40,current_date,2,
 '{"category":"Other","name":"Existing target","package_weight":null,"package_unit":null}'::jsonb);
select public.edit_inventory_purchase('a3e70000-0000-0000-0000-000000000005','a3e20000-0000-0000-0000-000000000001',
 'a3e50000-0000-0000-0000-000000000003',4,'kg',40,current_date,2,
 '{"category":"Other","name":"Existing target","package_weight":null,"package_unit":null}'::jsonb);
select pg_temp.check_reprice((select previous_quantity is null and quantity_after is null and quantity=4 from public.inventory_receipts
 where id='a3e50000-0000-0000-0000-000000000003'),'Unknown balance at historical target insertion is preserved honestly');
select pg_temp.check_reprice((select previous_quantity=4 and quantity_after=7 from public.inventory_receipts
 where id='a3e50000-0000-0000-0000-000000000005'),'Later target snapshots receive moved quantity once');
select pg_temp.check_reprice((select sum((r->>'remaining')::numeric)=7 and sum((r->>'total')::numeric)=7
 from jsonb_array_elements(public.get_inventory_stock('a3e20000-0000-0000-0000-000000000001')) r
 where r->>'name'='Existing target'),'Current target stock and restock total conserve moved stock');
-- Explicit zero correction is legal even after use.
select public.edit_inventory_purchase('a3e70000-0000-0000-0000-000000000006','a3e20000-0000-0000-0000-000000000001',
 'a3e50000-0000-0000-0000-000000000001',50,'kg',0,current_date,1);
select pg_temp.check_reprice((select cost=100 from public.inventory_usage where product_id=:'feed'),'Zero-price consumed purchase correctly reduces historic cost');
-- Existing private-ledger guards remain effective outside authorized repricing.
do $$ begin
 begin update public.inventory_allocations set unit_cost=999;
 raise exception 'FAILED: client repriced allocations directly'; exception when insufficient_privilege then null; end;
 begin perform public.reprice_inventory_receipt('a3e50000-0000-0000-0000-000000000001');
 raise exception 'FAILED: client called private receipt repricing'; exception when insufficient_privilege then null; end;
 begin perform public.reprice_store_pl_ledger('a3e20000-0000-0000-0000-000000000001');
 raise exception 'FAILED: client called private PL repricing'; exception when insufficient_privilege then null; end;
end $$;
rollback;
