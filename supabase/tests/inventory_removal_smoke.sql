\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('b1000000-0000-0000-0000-000000000001','+919700000081','{"full_name":"Removal owner"}'),
 ('b1000000-0000-0000-0000-000000000002','+919700000082','{"full_name":"Other removal owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('b2000000-0000-0000-0000-000000000001','Removal farm','b1000000-0000-0000-0000-000000000001'),
 ('b2000000-0000-0000-0000-000000000002','Other farm','b1000000-0000-0000-0000-000000000002');
select set_config('request.jwt.claim.sub','b1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','b3000000-0000-0000-0000-000000000001','farm_id','b2000000-0000-0000-0000-000000000001','name','Removal pond','species','VANNAMEI','boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('b3000000-0000-0000-0000-000000000001','b4000000-0000-0000-0000-000000000001',12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Test','VANNAMEI');
select public.add_inventory_purchase('b5000000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000001','Feed','CP','CP',2,4,'bags',25,'bags',1000) feed \gset
select public.save_inventory_feed_record('b3000000-0000-0000-0000-000000000001',current_date-20,null,array[0,0,0,0]::numeric[],50,'08:00','',:'feed');
-- Two bags remain. Attempting to remove ten is atomic and must fail.
do $$ begin
 begin perform public.remove_inventory_stock('b6000000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000001',(select id from public.inventory_products where brand='CP'),10,'bags');
 raise exception 'FAILED: Oversell accepted'; exception when sqlstate '22023' then
 if sqlerrm not like 'Only 50 kg%' then raise; end if; end;
 begin perform public.remove_inventory_stock('b6000000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000001',gen_random_uuid(),1,'kg');
 raise exception 'FAILED: Missing stock accepted'; exception when sqlstate '22023' then null; end;
 begin perform public.remove_inventory_stock('b6000000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000001',(select id from public.inventory_products where brand='CP'),1,'L');
 raise exception 'FAILED: Wrong unit accepted'; exception when sqlstate '22023' then null; end;
 begin perform public.remove_inventory_stock('b6000000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000001',(select id from public.inventory_products where brand='CP'),0.0001,'kg');
 raise exception 'FAILED: Precision accepted'; exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.assert_true((select sum(remaining)=50 from public.inventory_receipts),'Rejected removals leave stock intact');
select public.remove_inventory_stock('b6000000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000001',:'feed',1,'bags');
select public.remove_inventory_stock('b6000000-0000-0000-0000-000000000001','b2000000-0000-0000-0000-000000000001',:'feed',1,'bags');
select pg_temp.assert_true((select count(*)=1 and sum(quantity)=25 and sum(cost)=1000 from public.inventory_removals),'Removal retry deducts once and records original FIFO cost');
select pg_temp.assert_true((select sum(quantity)=100 and sum(remaining)=25 from public.inventory_receipts),'Purchased total is preserved');
select pg_temp.assert_true((public.get_inventory_pond_usage('b2000000-0000-0000-0000-000000000001')->0->>'total_cost')::numeric=2000,'Removal is separate from pond costs');
select public.add_inventory_purchase('b5000000-0000-0000-0000-000000000002','b2000000-0000-0000-0000-000000000001','Feed','CP','CP',2,2,'bags',25,'bags',2000);
select public.remove_inventory_stock('b6000000-0000-0000-0000-000000000002','b2000000-0000-0000-0000-000000000001',:'feed',2,'bags');
select pg_temp.assert_true((select cost=3000 from public.inventory_removals where id='b6000000-0000-0000-0000-000000000002'),'Removal consumes FIFO lots at purchase prices');
select pg_temp.assert_true((public.get_inventory_pond_usage('b2000000-0000-0000-0000-000000000001')->0->>'total_cost')::numeric=2000,'Later removal leaves historical pond cost unchanged');
select public.save_inventory_feed_record('b3000000-0000-0000-0000-000000000001',current_date-20,null,array[0,0,0,0]::numeric[],25,'08:00','',:'feed');
select pg_temp.assert_true((select sum(remaining)=50 from public.inventory_receipts),'Pond correction restores its own allocation only');
select public.remove_inventory_stock('b6000000-0000-0000-0000-000000000003','b2000000-0000-0000-0000-000000000001',:'feed',50,'kg');
select public.remove_inventory_stock('b6000000-0000-0000-0000-000000000003','b2000000-0000-0000-0000-000000000001',:'feed',50,'kg');
do $$ begin
 begin perform public.remove_inventory_stock('b6000000-0000-0000-0000-000000000004','b2000000-0000-0000-0000-000000000001',(select id from public.inventory_products where brand='CP'),1,'bags');
 raise exception 'FAILED: Empty stock accepted'; exception when sqlstate '22023' then
 if sqlerrm not like '%no stock available%' then raise; end if; end;
 begin perform public.remove_inventory_stock('b6000000-0000-0000-0000-000000000003','b2000000-0000-0000-0000-000000000001',(select id from public.inventory_products where brand='CP'),1,'bags');
 raise exception 'FAILED: Changed retry accepted'; exception when sqlstate '22023' then null; end;
 begin delete from public.inventory_removals; raise exception 'FAILED: Client can delete audit'; exception when insufficient_privilege then null; end;
end $$;
select public.add_inventory_purchase('b5000000-0000-0000-0000-000000000003','b2000000-0000-0000-0000-000000000001','Probiotics','Bio',null,null,10,'packets',0.5,'packets',500) bio \gset
select public.remove_inventory_stock('b6000000-0000-0000-0000-000000000005','b2000000-0000-0000-0000-000000000001',:'bio',3,'packets');
select pg_temp.assert_true((select remaining=3.5 from public.inventory_receipts where product_id=:'bio'),'Package conversion is based on stored weight');
select public.add_inventory_purchase('b5000000-0000-0000-0000-000000000004','b2000000-0000-0000-0000-000000000001','Chemicals','Liquid',null,null,10,'L',null,null,500) liquid \gset
select public.remove_inventory_stock('b6000000-0000-0000-0000-000000000006','b2000000-0000-0000-0000-000000000001',:'liquid',2,'L');
select pg_temp.assert_true((select remaining=8 from public.inventory_receipts where product_id=:'liquid'),'Liquid units preserved');
select pg_temp.assert_true((select sum(r.quantity)=sum(r.remaining)+coalesce((select sum(quantity) from public.inventory_allocations),0)+coalesce((select sum(quantity) from public.inventory_removal_allocations),0) from public.inventory_receipts r),'Purchased stock balances remaining, pond usage and removals');
select set_config('request.jwt.claim.sub','b1000000-0000-0000-0000-000000000002',true);
select pg_temp.assert_true((select count(*)=0 from public.inventory_removals),'Other owner cannot read removal ledger');
select pg_temp.assert_true((select count(*)=0 from public.inventory_removal_allocations),'Other owner cannot read removal costs');
do $$ begin
 begin perform public.remove_inventory_stock('b6000000-0000-0000-0000-000000000007','b2000000-0000-0000-0000-000000000001',gen_random_uuid(),1,'kg');
 raise exception 'FAILED: Cross-farm removal accepted'; exception when insufficient_privilege then null; end;
 begin perform public.remove_inventory_stock('b6000000-0000-0000-0000-000000000007','b2000000-0000-0000-0000-000000000002',(select id from public.inventory_products limit 1),1,'kg');
 raise exception 'FAILED: Other product accepted'; exception when sqlstate '22023' then null; end;
end $$;
rollback;
