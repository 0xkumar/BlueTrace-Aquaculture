\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_store_cost(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('b7100000-0000-0000-0000-000000000001','+919700000751','{"full_name":"Store economics owner"}'),
 ('b7100000-0000-0000-0000-000000000002','+919700000752','{"full_name":"Store economics reader"}'),
 ('b7100000-0000-0000-0000-000000000003','+919700000753','{"full_name":"Other economics owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('b7200000-0000-0000-0000-000000000001','Store economics farm','b7100000-0000-0000-0000-000000000001','Asia/Kolkata');
insert into public.farm_members(farm_id,user_id,role,can_view_financials) values
 ('b7200000-0000-0000-0000-000000000001','b7100000-0000-0000-0000-000000000002','WORKER',false);
select set_config('request.jwt.claim.sub','b7100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','b7300000-0000-0000-0000-000000000001','farm_id','b7200000-0000-0000-0000-000000000001',
 'name','Store economics pond','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
),null,null);
reset role;
insert into public.farm_member_pond_access(farm_member_id,pond_id,permission_level)
 select id,'b7300000-0000-0000-0000-000000000001','READ' from public.farm_members
 where farm_id='b7200000-0000-0000-0000-000000000001' and user_id='b7100000-0000-0000-0000-000000000002';
set local role authenticated;
select public.create_pond_cycle('b7300000-0000-0000-0000-000000000001','b7400000-0000-0000-0000-000000000001',
 10000,current_date-30,date_trunc('month',current_date)::date,3,'Test','VANNAMEI',0);
-- Model a cycle whose day-by-day records start after stocking. A newly
-- registered old cycle otherwise treats yesterday as its opening-feed cutoff.
reset role;
update public.pond_crop_cycles set previous_feed_through=stocking_date
 where id='b7400000-0000-0000-0000-000000000001';
set local role authenticated;

-- Two farmer-entered purchase prices, independent of the admin catalog price.
select public.add_inventory_purchase('b7500000-0000-0000-0000-000000000001','b7200000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,2,'bags',25,'bags',1000) feed_item \gset
select public.add_inventory_purchase('b7500000-0000-0000-0000-000000000002','b7200000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,2,'bags',25,'bags',2000);
select public.add_inventory_purchase('b7500000-0000-0000-0000-000000000003','b7200000-0000-0000-0000-000000000001',
 'Probiotics','Economics Bio',null,null,10,'kg',1,'packets',1000) treatment_item \gset
select feed_product_id as catalog_feed from public.inventory_products where id=:'feed_item' \gset
select public.save_pond_record_entries('b7300000-0000-0000-0000-000000000001',true,jsonb_build_array(
 jsonb_build_object('id','b7600000-0000-0000-0000-000000000001','date',current_date-5,'session',1,
   'name','Avanthi Feed 2','quantity',60,'inventory_product_id',:'feed_item'),
 jsonb_build_object('id','b7600000-0000-0000-0000-000000000004','date',current_date-5,'session',4,
   'name','Fresh outside feed','quantity',7)));
select public.save_pond_record_entries('b7300000-0000-0000-0000-000000000001',false,jsonb_build_array(
 jsonb_build_object('id','b7700000-0000-0000-0000-000000000001','date',current_date-5,
   'name','Economics Bio','quantity',2,'inventory_product_id',:'treatment_item'),
 jsonb_build_object('id','b7700000-0000-0000-0000-000000000003','date',current_date-5,
   'name','Fresh outside treatment','quantity',3)));
insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by) values
 ('b7300000-0000-0000-0000-000000000001',current_date-30,'PL purchase',500,auth.uid()),
 ('b7300000-0000-0000-0000-000000000001',current_date-30,'Transportation',100,auth.uid());

-- Reproduce historical priced outside entries, including the SAME feed identity
-- as the Store entry. The source association, never its name/brand, sets cost.
reset role;
insert into public.feed_prices(feed_product_id,price_per_kg,effective_from,created_by_admin)
 values(:'catalog_feed',999,now()-interval '60 days','b7100000-0000-0000-0000-000000000001');
insert into public.feed_products(id,brand,product_name,stage,active) values
 ('b7800000-0000-0000-0000-000000000001','','Legacy manual feed','FARMER_MANUAL_NAME',false);
select coalesce(current_setting('aqualedger.inline_record_write',true),'') as fixture_previous_inline,
 coalesce(current_setting('aqualedger.inventory_write',true),'') as fixture_previous_inventory \gset
select set_config('aqualedger.inline_record_write','yes',true),set_config('aqualedger.inventory_write','yes',true);
insert into public.pond_feed_entries(id,pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,cost_snapshot,entered_by) values
 ('b7600000-0000-0000-0000-000000000002','b7300000-0000-0000-0000-000000000001',current_date-5,2,:'catalog_feed',10,999,9990,'b7100000-0000-0000-0000-000000000001'),
 ('b7600000-0000-0000-0000-000000000003','b7300000-0000-0000-0000-000000000001',current_date-5,3,'b7800000-0000-0000-0000-000000000001',5,123,615,'b7100000-0000-0000-0000-000000000001');
insert into public.pond_application_entries(id,pond_id,application_date,treatment_date,display_name_snapshot,quantity,unit,amount,entered_by)
 values('b7700000-0000-0000-0000-000000000002','b7300000-0000-0000-0000-000000000001',
   (current_date-5)::timestamptz,current_date-5,'Economics Bio',2,'kg',9999,'b7100000-0000-0000-0000-000000000001');
select set_config('aqualedger.inline_record_write',:'fixture_previous_inline',true),
 set_config('aqualedger.inventory_write',:'fixture_previous_inventory',true);
select pg_temp.check_store_cost((select cost_snapshot=2800 and unit_price_snapshot=46.67 from public.pond_feed_entries
 where id='b7600000-0000-0000-0000-000000000001'),'Store feed uses 50kg at 40 plus 10kg at 80, not admin price');
select pg_temp.check_store_cost((select amount=200 from public.pond_application_entries
 where id='b7700000-0000-0000-0000-000000000001'),'Store treatment uses the saved purchase price');
set local role authenticated;
select pg_temp.check_store_cost((select feed_cost=2800 and application_cost=200 and other_expenses=600 and total_expenditure=3600
 from public.get_pond_cycle_financials('b7300000-0000-0000-0000-000000000001')),'Current economics excludes every outside price and retains explicit PL/transport');
select pg_temp.check_store_cost((select feed_cost=2800 and application_cost=200 and total_expenditure=3600
 from public.get_pond_financials('b7300000-0000-0000-0000-000000000001')),'All-time economics follows Store source, not saved outside catalog/manual price');
select pg_temp.check_store_cost((select (r->>'total_cost')::numeric=3000
 from jsonb_array_elements(public.get_inventory_pond_usage('b7200000-0000-0000-0000-000000000001')) r
 where r->>'id'='b7400000-0000-0000-0000-000000000001'),'Store overview excludes priced outside feed and treatment');
do $$ declare history jsonb; rows jsonb; begin
 history:=public.get_pond_cycle_history('b7300000-0000-0000-0000-000000000001','b7400000-0000-0000-0000-000000000001');
 perform pg_temp.check_store_cost((history->'financials'->>'total_feed_cost_rupees')::numeric=2800
   and (history->'financials'->>'application_expenses_rupees')::numeric=200
   and (history->'financials'->>'total_expenditure')::numeric=3600,'Cycle history agrees with Store-only economics');
 perform pg_temp.check_store_cost((history->'financials'->>'total_feed_kg')::numeric=82
   and jsonb_array_length(history->'feeds')=4 and jsonb_array_length(history->'applications')=3,
   'Outside feed and treatment remain visible and all feed kilograms still count');
 perform pg_temp.check_store_cost((history->'financials'->>'has_unpriced_feed')::boolean
   and (history->'financials'->>'has_unpriced_applications')::boolean
   and not (history->'financials'->>'costs_complete')::boolean,'Outside costs remain unknown rather than complete zero-cost activities');
 perform pg_temp.check_store_cost((select bool_and(e->'cost_snapshot'='null'::jsonb and e->'unit_price_snapshot'='null'::jsonb)
   from jsonb_array_elements(history->'feeds') e where e->>'inventory_product_id' is null),
   'History masks legacy outside price and cost for owners');
 perform pg_temp.check_store_cost((select bool_and(e->'amount'='null'::jsonb)
   from jsonb_array_elements(history->'applications') e where e->>'inventory_product_id' is null),
   'History masks legacy outside treatment amount for owners');
 rows:=public.get_inventory_crop_usage('b7400000-0000-0000-0000-000000000001');
 perform pg_temp.check_store_cost((select sum((r->>'cost')::numeric)=3000 from jsonb_array_elements(rows) r),
   'Usage rows total only farmer Store purchase costs');
 perform pg_temp.check_store_cost((select count(*)=5 and bool_and(r->'cost'='null'::jsonb and (r->>'has_unpriced')::boolean)
   from jsonb_array_elements(rows) r where not (r->>'from_inventory')::boolean),
   'Every outside usage row is unpriced even when legacy monetary snapshots exist');
 perform pg_temp.check_store_cost((select sum((r->>'quantity')::numeric)=82
   from jsonb_array_elements(rows) r where r->>'source'='Feed'),'Usage preserves all feed quantities');
 rows:=public.get_store_crop_report('b7400000-0000-0000-0000-000000000001')->'rows';
 perform pg_temp.check_store_cost((select sum((r->>'cost')::numeric)=3000 from jsonb_array_elements(rows) r),
   'Full Store report also excludes outside prices');
end $$;

-- A Store-to-outside edit releases actual lots and removes its economic cost.
select public.save_pond_record_entries('b7300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','b7600000-0000-0000-0000-000000000001','date',current_date-5,'session',1,'name','Avanthi Feed 2',
 'quantity',60,'feed_product_id',:'catalog_feed','expected_revision',
 (select updated_at from public.pond_feed_entries where id='b7600000-0000-0000-0000-000000000001'))));
select pg_temp.check_store_cost((select feed_cost=0 and application_cost=200 and total_expenditure=800
 from public.get_pond_cycle_financials('b7300000-0000-0000-0000-000000000001')),
 'Choosing No immediately excludes feed from economics even for the same Avanthi catalog product');
select pg_temp.check_store_cost((select sum(remaining)=100 from public.inventory_receipts where product_id=:'feed_item'),
 'Choosing No restores both original receipt quantities');
-- Switching back to Yes must use the same real FIFO costs and deduct only once.
select public.save_pond_record_entries('b7300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','b7600000-0000-0000-0000-000000000001','date',current_date-5,'session',1,'name','Avanthi Feed 2',
 'quantity',60,'inventory_product_id',:'feed_item','expected_revision',
 (select updated_at from public.pond_feed_entries where id='b7600000-0000-0000-0000-000000000001'))));
select pg_temp.check_store_cost((select feed_cost=2800 from public.get_pond_cycle_financials('b7300000-0000-0000-0000-000000000001')),
 'Choosing Yes again uses the original purchase lots, not the admin price');
select public.save_pond_record_entries('b7300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','b7700000-0000-0000-0000-000000000001','date',current_date-5,'name','Economics Bio','quantity',2,
 'expected_revision',(select updated_at from public.pond_application_entries where id='b7700000-0000-0000-0000-000000000001'))));
select pg_temp.check_store_cost((select application_cost=0 from public.get_pond_cycle_financials('b7300000-0000-0000-0000-000000000001')),
 'Choosing No for treatment removes its Store cost');
select pg_temp.check_store_cost((select sum(remaining)=10 from public.inventory_receipts where product_id=:'treatment_item'),
 'Choosing No for treatment restores Store stock');
select public.save_pond_record_entries('b7300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','b7700000-0000-0000-0000-000000000001','date',current_date-5,'name','Economics Bio','quantity',2,
 'inventory_product_id',:'treatment_item','expected_revision',
 (select updated_at from public.pond_application_entries where id='b7700000-0000-0000-0000-000000000001'))));

-- A later Store receipt never reprices an earlier pond feeding.
select public.add_inventory_purchase('b7500000-0000-0000-0000-000000000004','b7200000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,1,'bags',25,'bags',2500);
select pg_temp.check_store_cost((select feed_cost=2800 and application_cost=200 and total_expenditure=3600
 from public.get_pond_cycle_financials('b7300000-0000-0000-0000-000000000001')),'Restocking at a new price does not reprice consumed Store lots');

-- Keep closed-cycle history and the new current cycle separate.
select public.close_pond_cycle('b7300000-0000-0000-0000-000000000001');
reset role;
update public.ponds set closed_at=now()-interval '2 days' where id='b7300000-0000-0000-0000-000000000001';
update public.pond_crop_cycles set closed_at=now()-interval '2 days' where id='b7400000-0000-0000-0000-000000000001';
set local role authenticated;
select public.create_pond_cycle('b7300000-0000-0000-0000-000000000001','b7400000-0000-0000-0000-000000000002',
 10000,current_date,date_trunc('month',current_date)::date,3,'Test','VANNAMEI',0);
select public.save_pond_record_entries('b7300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','b7600000-0000-0000-0000-000000000005','date',current_date,'session',1,'name','Avanthi Feed 2',
 'quantity',5,'inventory_product_id',:'feed_item')));
select pg_temp.check_store_cost((select feed_cost=400 and application_cost=0 and other_expenses=0
 from public.get_pond_cycle_financials('b7300000-0000-0000-0000-000000000001')),'New cycle uses the remaining old 80/kg receipt and excludes previous cycle costs');
select pg_temp.check_store_cost((public.get_pond_cycle_history('b7300000-0000-0000-0000-000000000001',
 'b7400000-0000-0000-0000-000000000001')->'financials'->>'total_expenditure')::numeric=3600,
 'Archived economics still excludes legacy outside prices');
select pg_temp.check_store_cost((select feed_cost=3200 and application_cost=200 and total_expenditure=4000
 from public.get_pond_financials('b7300000-0000-0000-0000-000000000001')),'All-time totals include Store costs from both cycles without outside prices');

-- The migration changes financial interpretation, preserving historical facts.
reset role;
select pg_temp.check_store_cost((select unit_price_snapshot=999 and cost_snapshot=9990 from public.pond_feed_entries
 where id='b7600000-0000-0000-0000-000000000002'),'Raw legacy outside price is retained for audit rather than rewritten');
select pg_temp.check_store_cost((select amount=9999 from public.pond_application_entries
 where id='b7700000-0000-0000-0000-000000000002'),'Raw historical outside treatment amount is preserved');

-- Operational access does not expose either Store prices or old outside prices.
select set_config('request.jwt.claim.sub','b7100000-0000-0000-0000-000000000002',true);
set local role authenticated;
do $$ declare h jsonb; begin
 h:=public.get_pond_cycle_history('b7300000-0000-0000-0000-000000000001','b7400000-0000-0000-0000-000000000001');
 perform pg_temp.check_store_cost(h->'financials'='null'::jsonb and jsonb_array_length(h->'feeds')=4,
   'Read-only members retain operational history without financial totals');
 perform pg_temp.check_store_cost((select bool_and(not(e ? 'cost_snapshot') and not(e ? 'unit_price_snapshot'))
   from jsonb_array_elements(h->'feeds') e),'Read-only members cannot see any financial feed fields');
 perform pg_temp.check_store_cost((select bool_and(not(e ? 'amount')) from jsonb_array_elements(h->'applications') e),
   'Read-only members cannot see any treatment price fields');
 begin
  perform public.get_pond_cycle_financials('b7300000-0000-0000-0000-000000000001');
  raise exception 'FAILED: Read-only member received economics';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','b7100000-0000-0000-0000-000000000003',true);
do $$ begin
 begin
  perform public.get_pond_cycle_history('b7300000-0000-0000-0000-000000000001','b7400000-0000-0000-0000-000000000001');
  raise exception 'FAILED: Other owner received pond history';
 exception when insufficient_privilege then null; end;
 begin
  perform public.get_inventory_crop_usage('b7400000-0000-0000-0000-000000000001');
  raise exception 'FAILED: Other owner received usage prices';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
