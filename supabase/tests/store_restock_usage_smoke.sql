\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$ begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a1000000-0000-0000-0000-000000000001','+919700000091','{"full_name":"Store report owner"}'),
 ('a1000000-0000-0000-0000-000000000002','+919700000092','{"full_name":"Unrelated report owner"}');
insert into public.farms(id,name,owner_user_id) values('a2000000-0000-0000-0000-000000000001','Store report farm','a1000000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','a3000000-0000-0000-0000-000000000001','farm_id','a2000000-0000-0000-0000-000000000001','name','Store report pond','species','VANNAMEI','boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('a3000000-0000-0000-0000-000000000001','a4000000-0000-0000-0000-000000000001',12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Test','VANNAMEI');
select public.add_inventory_purchase('a5000000-0000-0000-0000-fffffffffff1','a2000000-0000-0000-0000-000000000001','Feed','Avanthi','Avanthi',1,1000,'kg',25,'bags',2400) feed \gset
select public.save_inventory_feed_record('a3000000-0000-0000-0000-000000000001',current_date-20,null,array[0,0,0,0]::numeric[],950,'08:00','',:'feed');
select pg_temp.assert_true((public.get_inventory_stock('a2000000-0000-0000-0000-000000000001')->0->>'remaining')::numeric=50,'First lot has 50 kg left at 96/kg');
select public.add_inventory_purchase('a5000000-0000-0000-0000-000000000001','a2000000-0000-0000-0000-000000000001','Feed','Avanthi','Avanthi',1,1000,'kg',25,'bags',2625);
-- Same-time receipts with reverse UUID order still consume insertion order.
reset role;
update public.inventory_receipts set received_at='2026-01-01' where product_id=:'feed';
set local role authenticated;
select pg_temp.assert_true((public.get_inventory_stock('a2000000-0000-0000-0000-000000000001')->0->>'total')::numeric=1050,'Restock Total = 50 remaining + 1000 new');
select pg_temp.assert_true((public.get_inventory_stock('a2000000-0000-0000-0000-000000000001')->0->>'purchased_total')::numeric=2000,'Original purchase quantities remain available for audit');
select public.save_inventory_feed_record('a3000000-0000-0000-0000-000000000001',current_date-19,null,array[0,0,0,0]::numeric[],100,'08:00','',:'feed');
select pg_temp.assert_true((select cost=10050 from public.inventory_usage where activity_date=current_date-19),'50 kg at 96 and 50 kg at 105 cost exactly 10050');
select public.remove_inventory_stock('a6000000-0000-0000-0000-000000000001','a2000000-0000-0000-0000-000000000001',:'feed',200,'kg');
select pg_temp.assert_true((select cost=21000 from public.inventory_removals),'Supplier return consumes unused stock at the remaining original price');
select pg_temp.assert_true((select feed_cost=101250 from public.get_pond_cycle_financials('a3000000-0000-0000-0000-000000000001')),'Supplier return leaves pond feed costs unchanged');
select public.add_inventory_purchase('a5000000-0000-0000-0000-000000000001','a2000000-0000-0000-0000-000000000001','Feed','Avanthi','Avanthi',1,1000,'kg',25,'bags',2625);
select pg_temp.assert_true((public.get_inventory_stock('a2000000-0000-0000-0000-000000000001')->0->>'total')::numeric=1050,'Retried purchase cannot reset the baseline after usage');
-- A second product exercises a return crossing both old/new prices before pond use.
select public.add_inventory_purchase('a5000000-0000-0000-0000-000000000003','a2000000-0000-0000-0000-000000000001','Feed','CP','CP',2,50,'kg',25,'bags',2400) cp \gset
select public.add_inventory_purchase('a5000000-0000-0000-0000-000000000004','a2000000-0000-0000-0000-000000000001','Feed','CP','CP',2,1000,'kg',25,'bags',2625);
select public.remove_inventory_stock('a6000000-0000-0000-0000-000000000002','a2000000-0000-0000-0000-000000000001',:'cp',100,'kg');
select pg_temp.assert_true((select cost=10050 from public.inventory_removals where product_id=:'cp'),'Supplier return also uses 50 at 96 then 50 at 105');
-- Restock baselines work for packaged probiotics, mineral bags and liquid units.
select public.add_inventory_purchase('a5000000-0000-0000-0000-000000000005','a2000000-0000-0000-0000-000000000001','Probiotics','Bio',null,null,10,'packets',1,'packets',500) bio \gset
select public.save_inventory_treatment('a6000000-0000-0000-0000-000000000003','a3000000-0000-0000-0000-000000000001',current_date-19,:'bio',2);
select public.add_inventory_purchase('a5000000-0000-0000-0000-000000000006','a2000000-0000-0000-0000-000000000001','Probiotics','Bio',null,null,10,'packets',1,'packets',1000);
select pg_temp.assert_true((select (r->>'total')::numeric=18 and (r->>'remaining')::numeric=18 from jsonb_array_elements(public.get_inventory_stock('a2000000-0000-0000-0000-000000000001')) r where r->>'id'=:'bio'),'Probiotic Total resets from remaining + new packets');
select pg_temp.assert_true((select amount=100 from public.pond_application_entries where inventory_product_id=:'bio'),'Later probiotic price leaves treatment cost unchanged');
select public.add_inventory_purchase('a5000000-0000-0000-0000-000000000007','a2000000-0000-0000-0000-000000000001','Minerals','Mineral',null,null,3,'bags',2,'bags',600) mineral \gset
select public.save_inventory_treatment('a6000000-0000-0000-0000-000000000004','a3000000-0000-0000-0000-000000000001',current_date-18,:'mineral',2);
select public.add_inventory_purchase('a5000000-0000-0000-0000-000000000008','a2000000-0000-0000-0000-000000000001','Chemicals','Liquid',null,null,10,'L',null,null,1000) chemical \gset
select public.save_inventory_treatment('a6000000-0000-0000-0000-000000000005','a3000000-0000-0000-0000-000000000001',current_date-18,:'chemical',1);
select public.add_inventory_purchase('a5000000-0000-0000-0000-000000000009','a2000000-0000-0000-0000-000000000001','Chemicals','Liquid',null,null,10,'L',null,null,2000);
select pg_temp.assert_true((select (r->>'total')::numeric=19 and (r->>'remaining')::numeric=19 from jsonb_array_elements(public.get_inventory_stock('a2000000-0000-0000-0000-000000000001')) r where r->>'id'=:'chemical'),'Chemical Total resets in its own litre unit');
insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by) values
 ('a3000000-0000-0000-0000-000000000001',current_date-30,'PL purchase',1000,'a1000000-0000-0000-0000-000000000001'),
 ('a3000000-0000-0000-0000-000000000001',current_date-30,'Transportation and other expenses',200,'a1000000-0000-0000-0000-000000000001'),
 ('a3000000-0000-0000-0000-000000000001',current_date-29,'Electricity',50,'a1000000-0000-0000-0000-000000000001');
select pg_temp.assert_true((public.get_store_crop_report('a4000000-0000-0000-0000-000000000001')->'expenses'->>'PL')::numeric=1000,'Report includes PL setup cost');
select pg_temp.assert_true((public.get_store_crop_report('a4000000-0000-0000-0000-000000000001')->'expenses'->>'Transportation')::numeric=200,'Report includes transportation setup cost');
select pg_temp.assert_true((select sum((r->>'cost')::numeric)=101650 from jsonb_array_elements(public.get_store_crop_report('a4000000-0000-0000-0000-000000000001')->'rows') r),'Report uses cost snapshots, not current prices');
select pg_temp.assert_true((select count(*)=1 from jsonb_array_elements(public.get_store_crop_report('a4000000-0000-0000-0000-000000000001')->'rows') r where r->>'category'='Probiotics'),'Probiotic usage is correctly categorised');
select pg_temp.assert_true((select total_expenditure=102900 from public.get_pond_cycle_financials('a3000000-0000-0000-0000-000000000001')),'Report product + setup totals match pond financials');
-- Unknown feed costs remain unknown in the report.
select public.save_named_feed_record('a3000000-0000-0000-0000-000000000001',current_date-17,'Local unpriced',array[0,0,0,0]::numeric[],10,'08:00','');
select pg_temp.assert_true((select count(*)=1 from jsonb_array_elements(public.get_store_crop_report('a4000000-0000-0000-0000-000000000001')->'rows') r where (r->>'has_unpriced')::boolean and r->'cost'='null'::jsonb),'Unpriced entries are never assigned invented costs');
select public.close_pond_cycle('a3000000-0000-0000-0000-000000000001');
reset role;
update public.ponds set closed_at=now()-interval '2 days' where id='a3000000-0000-0000-0000-000000000001';
update public.pond_crop_cycles set closed_at=now()-interval '2 days' where id='a4000000-0000-0000-0000-000000000001';
set local role authenticated;
select public.create_pond_cycle('a3000000-0000-0000-0000-000000000001','a4000000-0000-0000-0000-000000000002',12000,current_date,date_trunc('month',current_date)::date,3,'Test','VANNAMEI');
insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by) values('a3000000-0000-0000-0000-000000000001',current_date,'PL purchase',5000,'a1000000-0000-0000-0000-000000000001');
select pg_temp.assert_true((public.get_store_crop_report('a4000000-0000-0000-0000-000000000001')->'expenses'->>'PL')::numeric=1000,'Closed culture retains its own PL cost');
select pg_temp.assert_true((public.get_store_crop_report('a4000000-0000-0000-0000-000000000002')->'expenses'->>'PL')::numeric=5000,'New culture does not inherit old manual expenses');
select pg_temp.assert_true(jsonb_array_length(public.get_store_crop_report('a4000000-0000-0000-0000-000000000002')->'rows')=0,'New culture does not show previous feed or treatments');
select set_config('request.jwt.claim.sub','a1000000-0000-0000-0000-000000000002',true);
do $$ begin
 begin perform public.get_store_crop_report('a4000000-0000-0000-0000-000000000001'); raise exception 'FAILED: Cross-farm costs visible'; exception when insufficient_privilege then null; end;
end $$;
rollback;
