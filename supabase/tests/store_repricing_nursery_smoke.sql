\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_reprice_nursery(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a2e10000-0000-0000-0000-000000000001','+919700007681','{"full_name":"Reprice nursery owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('a2e20000-0000-0000-0000-000000000001','Reprice nursery farm','a2e10000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','a2e10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','a2e30000-0000-0000-0000-000000000001','farm_id','a2e20000-0000-0000-0000-000000000001',
 'name','Reprice nursery A','species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
select public.save_store_pl_record('a2e40000-0000-0000-0000-000000000001','a2e20000-0000-0000-0000-000000000001',
 current_date,false,500000,0,0.002,1000,0);
select public.start_pond_cycle('a2e30000-0000-0000-0000-000000000001','a2e50000-0000-0000-0000-000000000001',
 500000,current_date-25,date_trunc('month',current_date)::date,3,'Test','VANNAMEI',0,true);
reset role;
update public.pond_crop_cycles set previous_feed_through=stocking_date where id='a2e50000-0000-0000-0000-000000000001';
set local role authenticated;
select public.add_inventory_purchase('a2e60000-0000-0000-0000-000000000001','a2e20000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,4,'bags',25,'bags',2500) feed_item \gset
select public.add_inventory_purchase('a2e60000-0000-0000-0000-000000000002','a2e20000-0000-0000-0000-000000000001',
 'Probiotics','Reprice Bio',null,null,10,'kg',1,'packets',500) bio_item \gset
select public.save_pond_record_entries('a2e30000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','a2e70000-0000-0000-0000-000000000001','date',current_date-3,'session',1,
 'name','Avanthi Feed 2','quantity',50,'inventory_product_id',:'feed_item')));
select public.save_pond_record_entries('a2e30000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','a2e70000-0000-0000-0000-000000000002','date',current_date-3,
 'name','Reprice Bio','quantity',1,'inventory_product_id',:'bio_item')));
insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by) values
 ('a2e30000-0000-0000-0000-000000000001',current_date-25,'Transportation',200,auth.uid()),
 ('a2e30000-0000-0000-0000-000000000001',current_date-3,'Electricity',40,auth.uid());
select public.shift_nursery_crop('a2e80000-0000-0000-0000-000000000001',
 'a2e30000-0000-0000-0000-000000000001',null,jsonb_build_object(
 'name','Reprice nursery B','check_tray_count',2,
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81.01,16],[81.011,16],[81.011,16.001],[81.01,16]]]}'::jsonb
 ),100000,current_date-2) destination_b \gset
select public.shift_nursery_crop('a2e80000-0000-0000-0000-000000000002',:'destination_b'::uuid,null,jsonb_build_object(
 'name','Reprice nursery C','check_tray_count',2,
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81.02,16],[81.021,16],[81.021,16.001],[81.02,16]]]}'::jsonb
 ),50000,current_date-1) destination_c \gset
select pg_temp.check_reprice_nursery((select feed_cost=500 and application_cost=5 and total_expenditure=629
 from public.get_pond_cycle_financials(:'destination_c'::uuid)),'Initial grandchild costs include its Store and setup shares');

-- Correct two consumed product bills and the fully used PL bill. Quantity,
-- biological feed, shrimp transfers and harvest revenue stay unchanged.
select public.edit_inventory_purchase('a2e90000-0000-0000-0000-000000000001','a2e20000-0000-0000-0000-000000000001',
 'a2e60000-0000-0000-0000-000000000001',4,'bags',8000,current_date,0);
select public.edit_inventory_purchase('a2e90000-0000-0000-0000-000000000002','a2e20000-0000-0000-0000-000000000001',
 'a2e60000-0000-0000-0000-000000000002',10,'kg',1000,current_date,0);
select public.edit_store_pl_record('a2e90000-0000-0000-0000-000000000003','a2e20000-0000-0000-0000-000000000001',
 'a2e40000-0000-0000-0000-000000000001',current_date,500000,0,0.004,2000,0,0);
select pg_temp.check_reprice_nursery((select feed_cost_rupees=800 and application_cost_rupees=20
 and pl_cost_rupees=400 and transport_cost_rupees=40 and other_cost_rupees=8
 from public.pond_nursery_transfer_allocations where transfer_id='a2e80000-0000-0000-0000-000000000001'),
 'Repricing updates the immediate nursery monetary allocation');
select pg_temp.check_reprice_nursery((select feed_cost_rupees=400 and application_cost_rupees=10
 and pl_cost_rupees=200 and transport_cost_rupees=20 and other_cost_rupees=4
 from public.pond_nursery_transfer_allocations where transfer_id='a2e80000-0000-0000-0000-000000000002'),
 'Repricing reaches the grandchild nursery without changing unrelated amounts');
select pg_temp.check_reprice_nursery((select feed_cost=400 and application_cost=10 and total_expenditure=634
 from public.get_pond_cycle_financials(:'destination_c'::uuid)),'Past grandchild financials use corrected Store prices');
select pg_temp.check_reprice_nursery((select total_expenditure=5072
 from public.get_pond_cycle_financials('a2e30000-0000-0000-0000-000000000001')),
 'Source pond retains exactly the corrected untransferred cost');
select pg_temp.check_reprice_nursery((select amount=2000 from public.manual_expenses
 where store_pl_record_id='a2e50000-0000-0000-0000-000000000001'),
 'Protected stocking expense follows the corrected purchase bill');
select pg_temp.check_reprice_nursery((select (h->'financials'->>'total_expenditure')::numeric=634
 from public.pond_nursery_transfers t cross join lateral public.get_pond_cycle_history(t.destination_pond_id,t.destination_crop_id) h
 where t.id='a2e80000-0000-0000-0000-000000000002'),'Archived cycle financials also refresh');
select pg_temp.check_reprice_nursery((select (r->>'total_cost')::numeric=634
 and (r->>'revenue')::numeric-(r->>'total_cost')::numeric=-634
 from jsonb_array_elements(public.get_store_batch_usage('a2e20000-0000-0000-0000-000000000001')) r
 where r->>'pond_id'=:'destination_c'),'Store batch profit follows corrected historic costs');
select pg_temp.check_reprice_nursery((select inherited_feed_kg=5 and pl_shifted=50000
 from public.pond_nursery_transfers where id='a2e80000-0000-0000-0000-000000000002'),
 'Price corrections preserve biological feed kilograms and transferred PL');
select public.edit_inventory_purchase('a2e90000-0000-0000-0000-000000000001','a2e20000-0000-0000-0000-000000000001',
 'a2e60000-0000-0000-0000-000000000001',4,'bags',8000,current_date,0);
select public.edit_store_pl_record('a2e90000-0000-0000-0000-000000000003','a2e20000-0000-0000-0000-000000000001',
 'a2e40000-0000-0000-0000-000000000001',current_date,500000,0,0.004,2000,0,0);
select pg_temp.check_reprice_nursery((select total_expenditure=634
 from public.get_pond_cycle_financials(:'destination_c'::uuid)),'Repricing retries do not duplicate cost adjustments');
do $$ begin
 begin perform public.reconcile_store_costs_after_reprice('a2e50000-0000-0000-0000-000000000001');
 raise exception 'FAILED: client called private nursery reprice'; exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.check_reprice_nursery((select sum(cost_delta)=0 and sum(quantity_delta)=0 from public.store_pl_cost_movements
 where farm_id='a2e20000-0000-0000-0000-000000000001'),'Repriced fully consumed PL pool conserves quantity and carrying cost');
rollback;
