\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('e1000000-0000-0000-0000-000000000001','+919700000071','{"full_name":"Stock owner"}'),
 ('e1000000-0000-0000-0000-000000000002','+919700000072','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values('e2000000-0000-0000-0000-000000000001','Inventory farm','e1000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','e1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','e3000000-0000-0000-0000-000000000001','farm_id','e2000000-0000-0000-0000-000000000001','name','Stock pond','species','VANNAMEI','boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('e3000000-0000-0000-0000-000000000001','e4000000-0000-0000-0000-000000000001',12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Test','VANNAMEI');
select public.add_inventory_purchase('e5000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,4,'bags',25,'bags',1000) feed \gset
select public.add_inventory_purchase('e5000000-0000-0000-0000-000000000001','e2000000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,4,'bags',25,'bags',1000);
select pg_temp.assert_true((select count(*)=1 and sum(quantity)=100 from public.inventory_receipts),'Purchase retry adds stock once');
select public.save_inventory_feed_record('e3000000-0000-0000-0000-000000000001',current_date-20,null,array[0,0,0,0]::numeric[],75,'08:00','',:'feed');
select public.save_inventory_feed_record('e3000000-0000-0000-0000-000000000001',current_date-20,null,array[25,25,25,0]::numeric[],75,'08:00','Breakdown',:'feed');
select pg_temp.assert_true((select sum(remaining)=25 from public.inventory_receipts),'Breakdown and retry do not deduct twice');
select pg_temp.assert_true((select feed_cost=3000 from public.get_pond_financials('e3000000-0000-0000-0000-000000000001')),'FIFO cost assigned to pond');
-- Later purchase at twice the price cannot change recorded historical cost.
select public.add_inventory_purchase('e5000000-0000-0000-0000-000000000002','e2000000-0000-0000-0000-000000000001','Feed','Avanti','Avanti',2,50,'kg',25,'bags',2000);
select pg_temp.assert_true((select feed_cost=3000 from public.get_pond_financials('e3000000-0000-0000-0000-000000000001')),'New price leaves old costs intact');
select public.save_inventory_feed_record('e3000000-0000-0000-0000-000000000001',current_date-20,null,array[25,25,25,0]::numeric[],125,'08:00','',:'feed');
select pg_temp.assert_true((select feed_cost=6000 from public.get_pond_financials('e3000000-0000-0000-0000-000000000001')),'Increase consumes old remainder then new lot');
select public.save_inventory_feed_record('e3000000-0000-0000-0000-000000000001',current_date-20,null,array[25,25,25,0]::numeric[],75,'08:00','',:'feed');
select pg_temp.assert_true((select feed_cost=3000 from public.get_pond_financials('e3000000-0000-0000-0000-000000000001')),'Decrease restores latest lot at original cost');
select pg_temp.assert_true((select sum(remaining)=75 from public.inventory_receipts),'Unused stock restored');
do $$ begin
 begin
  perform public.save_inventory_feed_record('e3000000-0000-0000-0000-000000000001',current_date,null,array[0,0,0,0]::numeric[],1000,'08:00','',(select id from public.inventory_products where category='Feed'));
  raise exception 'FAILED: Oversell accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.delete_feed('e3000000-0000-0000-0000-000000000001',current_date-20,1);
  raise exception 'FAILED: Inventory feed deleted without returning stock';
 exception when raise_exception then if sqlerrm like 'FAILED:%' then raise; end if; end;
end $$;
select pg_temp.assert_true((select sum(remaining)=75 from public.inventory_receipts),'Oversell rolls back');
-- Packaged treatment has exact cost and retries do not duplicate application rows.
select public.add_inventory_purchase('e5000000-0000-0000-0000-000000000003','e2000000-0000-0000-0000-000000000001','Probiotics','Bio mix',null,null,10,'packets',0.5,'packets',500) bio \gset
select public.save_inventory_treatment('e6000000-0000-0000-0000-000000000001','e3000000-0000-0000-0000-000000000001',current_date-19,:'bio',1.5);
select public.save_inventory_treatment('e6000000-0000-0000-0000-000000000001','e3000000-0000-0000-0000-000000000001',current_date-19,:'bio',1.5);
select pg_temp.assert_true((select count(*)=1 and sum(amount)=150 from public.pond_application_entries where pond_id='e3000000-0000-0000-0000-000000000001'),'Treatment retry and snapshot cost');
select pg_temp.assert_true((select remaining=3.5 from public.inventory_receipts where product_id=:'bio'),'Package conversion to kg');
select pg_temp.assert_true((public.get_inventory_pond_usage('e2000000-0000-0000-0000-000000000001')->0->>'total_cost')::numeric=3150,'Crop includes inventory costs once');
select pg_temp.assert_true(jsonb_array_length(public.get_inventory_crop_usage('e4000000-0000-0000-0000-000000000001'))=2,'Dated feed and treatment report');
select public.close_pond_cycle('e3000000-0000-0000-0000-000000000001');
reset role;
update public.ponds set closed_at=now()-interval '10 days' where id='e3000000-0000-0000-0000-000000000001';
update public.pond_crop_cycles set closed_at=now()-interval '10 days' where id='e4000000-0000-0000-0000-000000000001';
set local role authenticated;
select public.create_pond_cycle('e3000000-0000-0000-0000-000000000001','e4000000-0000-0000-0000-000000000002',12000,current_date,date_trunc('month',current_date)::date,3,'Test','VANNAMEI');
select pg_temp.assert_true((select sum(remaining)=78.5 from public.inventory_receipts),'Farm stock survives new culture');
select public.save_inventory_feed_record('e3000000-0000-0000-0000-000000000001',current_date,null,array[0,0,0,0]::numeric[],50,'08:00','',:'feed');
select pg_temp.assert_true((select cost=3000 from public.inventory_usage where crop_id='e4000000-0000-0000-0000-000000000002'),'New crop reuses farm stock');
-- Return stock when switching this day to a priced external feed.
reset role;
insert into public.feed_products(brand,product_name) values('External','Feed 1') returning id external \gset
insert into public.feed_prices(feed_product_id,price_per_kg,effective_from,created_by_admin) values(:'external',60,now()-interval '60 days','e1000000-0000-0000-0000-000000000001');
set local role authenticated;
select public.save_inventory_feed_record('e3000000-0000-0000-0000-000000000001',current_date,:'external',array[0,0,0,0]::numeric[],50,'08:00','',null);
select pg_temp.assert_true((select sum(remaining)=78.5 from public.inventory_receipts),'From Inventory No returns former allocation');
select pg_temp.assert_true((select feed_cost=3000 from public.get_pond_cycle_financials('e3000000-0000-0000-0000-000000000001')),'External feed cost retained');
select set_config('request.jwt.claim.sub','e1000000-0000-0000-0000-000000000002',true);
select pg_temp.assert_true((select count(*)=0 from public.inventory_receipts),'Other owner cannot see receipts');
do $$ begin
 begin perform public.get_inventory_stock('e2000000-0000-0000-0000-000000000001');raise exception 'FAILED: Cross-farm stock access'; exception when insufficient_privilege then null;end;
 begin perform public.save_inventory_treatment('e6000000-0000-0000-0000-000000000002','e3000000-0000-0000-0000-000000000001',current_date,(select id from public.inventory_products limit 1),1);raise exception 'FAILED: Cross-farm consumption';exception when insufficient_privilege then null;end;
 begin perform public.get_inventory_crop_usage('e4000000-0000-0000-0000-000000000001');raise exception 'FAILED: Cross-farm costs leaked';exception when insufficient_privilege then null;end;
end $$;
rollback;
