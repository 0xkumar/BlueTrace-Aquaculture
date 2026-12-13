\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_store_shift(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('f8100000-0000-0000-0000-000000000001','+919700000761','{"full_name":"Store shift owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('f8200000-0000-0000-0000-000000000001','Store shift farm','f8100000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','f8100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','f8300000-0000-0000-0000-000000000001','farm_id','f8200000-0000-0000-0000-000000000001',
 'name','Store nursery A','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
),null,null);
select public.create_pond_cycle('f8300000-0000-0000-0000-000000000001','f8400000-0000-0000-0000-000000000001',
 500000,current_date-25,date_trunc('month',current_date)::date,3,'Test','VANNAMEI',0);
-- These fixture records represent recorded days after an initial zero-feed
-- stocking balance, rather than activity already included in a late opening sum.
reset role;
update public.pond_crop_cycles set previous_feed_through=stocking_date
 where id='f8400000-0000-0000-0000-000000000001';
set local role authenticated;
select public.add_inventory_purchase('f8500000-0000-0000-0000-000000000001','f8200000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',2,4,'bags',25,'bags',2500) feed_item \gset
select public.add_inventory_purchase('f8500000-0000-0000-0000-000000000002','f8200000-0000-0000-0000-000000000001',
 'Probiotics','Shift Bio',null,null,10,'kg',1,'packets',500) bio_item \gset
select feed_product_id as catalog_feed from public.inventory_products where id=:'feed_item' \gset
select public.save_pond_record_entries('f8300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','f8600000-0000-0000-0000-000000000001','date',current_date-3,'session',1,'name','Avanthi Feed 2',
 'quantity',50,'inventory_product_id',:'feed_item')));
select public.save_pond_record_entries('f8300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','f8700000-0000-0000-0000-000000000001','date',current_date-3,'name','Shift Bio','quantity',1,
 'inventory_product_id',:'bio_item')));
insert into public.manual_expenses(pond_id,expense_date,category,amount,entered_by) values
 ('f8300000-0000-0000-0000-000000000001',current_date-25,'PL purchase',1000,auth.uid()),
 ('f8300000-0000-0000-0000-000000000001',current_date-25,'Transportation',200,auth.uid()),
 ('f8300000-0000-0000-0000-000000000001',current_date-3,'Electricity',40,auth.uid());
reset role;
select coalesce(current_setting('aqualedger.inline_record_write',true),'') as fixture_previous_inline,
 coalesce(current_setting('aqualedger.inventory_write',true),'') as fixture_previous_inventory \gset
select set_config('aqualedger.inline_record_write','yes',true),set_config('aqualedger.inventory_write','yes',true);
insert into public.pond_feed_entries(id,pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,cost_snapshot,entered_by)
 values('f8600000-0000-0000-0000-000000000002','f8300000-0000-0000-0000-000000000001',current_date-3,2,
   :'catalog_feed',50,999,49950,'f8100000-0000-0000-0000-000000000001');
insert into public.pond_application_entries(id,pond_id,application_date,treatment_date,display_name_snapshot,quantity,unit,amount,entered_by)
 values('f8700000-0000-0000-0000-000000000002','f8300000-0000-0000-0000-000000000001',
   (current_date-3)::timestamptz,current_date-3,'Outside Shift Bio',1,'kg',500,'f8100000-0000-0000-0000-000000000001');
select set_config('aqualedger.inline_record_write',:'fixture_previous_inline',true),
 set_config('aqualedger.inventory_write',:'fixture_previous_inventory',true);
set local role authenticated;
select pg_temp.check_store_shift((select (q->>'inherited_feed_kg')::numeric=20
 and (q->>'inherited_feed_cost_rupees')::numeric=1000
 and (q->>'inherited_application_cost_rupees')::numeric=10
 and (q->>'inherited_pl_cost_rupees')::numeric=200
 and (q->>'inherited_transport_cost_rupees')::numeric=40
 and (q->>'inherited_other_cost_rupees')::numeric=8
 from public.preview_nursery_shift('f8300000-0000-0000-0000-000000000001',null,100000,current_date-2) q),
 'Nursery preview uses all feed kg but only Store feed/treatment costs');
select public.shift_nursery_crop('f8800000-0000-0000-0000-000000000001',
 'f8300000-0000-0000-0000-000000000001',null,jsonb_build_object(
 'name','Store nursery B','check_tray_count',2,
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81.01,16],[81.011,16],[81.011,16.001],[81.01,16]]]}'::jsonb
 ),100000,current_date-2) destination_b \gset
select pg_temp.check_store_shift((select feed_cost_rupees=1000 and application_cost_rupees=10
 and pl_cost_rupees=200 and transport_cost_rupees=40 and other_cost_rupees=8
 from public.pond_nursery_transfer_allocations where transfer_id='f8800000-0000-0000-0000-000000000001'),
 'Actual nursery allocation follows the Store-only preview');
select pg_temp.check_store_shift((select (q->>'inherited_feed_kg')::numeric=10
 and (q->>'inherited_feed_cost_rupees')::numeric=500 and (q->>'inherited_application_cost_rupees')::numeric=5
 from public.preview_nursery_shift(:'destination_b'::uuid,null,50000,current_date-1) q),
 'Downstream nursery preview uses inherited Store costs without losing outside feed kg');
select public.shift_nursery_crop('f8800000-0000-0000-0000-000000000002',:'destination_b'::uuid,null,jsonb_build_object(
 'name','Store nursery C','check_tray_count',2,
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81.02,16],[81.021,16],[81.021,16.001],[81.02,16]]]}'::jsonb
 ),50000,current_date-1) destination_c \gset
select pg_temp.check_store_shift((select feed_cost=4000 and application_cost=40 and other_expenses=992
 from public.get_pond_cycle_financials('f8300000-0000-0000-0000-000000000001')),
 'Source retains its Store cost share and excludes historical outside prices');
select pg_temp.check_store_shift((select feed_cost=500 and application_cost=5 and other_expenses=124
 from public.get_pond_cycle_financials(:'destination_b'::uuid)) and
 (select feed_cost=500 and application_cost=5 and other_expenses=124
 from public.get_pond_cycle_financials(:'destination_c'::uuid)),
 'Two downstream ponds split only real Store costs and explicit setup expenses');
do $$ declare t record; h jsonb; begin
 for t in select destination_pond_id,destination_crop_id from public.pond_nursery_transfers
   where id in ('f8800000-0000-0000-0000-000000000001','f8800000-0000-0000-0000-000000000002')
 loop
  h:=public.get_pond_cycle_history(t.destination_pond_id,t.destination_crop_id);
  perform pg_temp.check_store_shift((h->'financials'->>'has_unpriced_feed')::boolean
    and (h->'financials'->>'has_unpriced_applications')::boolean
    and not (h->'financials'->>'costs_complete')::boolean,
    'Inherited outside feed and treatment remain unknown throughout nursery history');
 end loop;
 perform pg_temp.check_store_shift((select count(*)=2 and bool_and((r->>'has_unpriced')::boolean)
   from jsonb_array_elements(public.get_store_batch_usage('f8200000-0000-0000-0000-000000000001')) r
   where r->>'pond_id' in (select destination_pond_id::text from public.pond_nursery_transfers
     where id in ('f8800000-0000-0000-0000-000000000001','f8800000-0000-0000-0000-000000000002'))),
   'Batch economics marks inherited unknown costs even without local outside records');
end $$;

-- Reproduce an installation with contaminated historical carried costs. Repair
-- recursively, without changing inherited kg, PL or unrelated cost categories.
reset role;
update public.pond_nursery_transfer_allocations set feed_cost_rupees=10000,application_cost_rupees=100
 where transfer_id='f8800000-0000-0000-0000-000000000001';
update public.pond_nursery_transfer_allocations set feed_cost_rupees=5000,application_cost_rupees=50
 where transfer_id='f8800000-0000-0000-0000-000000000002';
select public.reconcile_nursery_store_costs('f8400000-0000-0000-0000-000000000001');
select public.reconcile_nursery_store_costs('f8400000-0000-0000-0000-000000000001');
select pg_temp.check_store_shift((select feed_cost_rupees=1000 and application_cost_rupees=10
 and pl_cost_rupees=200 and transport_cost_rupees=40 and other_cost_rupees=8
 from public.pond_nursery_transfer_allocations where transfer_id='f8800000-0000-0000-0000-000000000001') and
 (select feed_cost_rupees=500 and application_cost_rupees=5 and pl_cost_rupees=100 and transport_cost_rupees=20 and other_cost_rupees=4
 from public.pond_nursery_transfer_allocations where transfer_id='f8800000-0000-0000-0000-000000000002'),
 'Existing allocations are repaired recursively and repeatably without repricing PL/transport/other expenses');
select pg_temp.check_store_shift((select inherited_feed_kg=20 and pl_shifted=100000
 from public.pond_nursery_transfers where id='f8800000-0000-0000-0000-000000000001') and
 (select inherited_feed_kg=10 and pl_shifted=50000 from public.pond_nursery_transfers
 where id='f8800000-0000-0000-0000-000000000002'),'Financial repair preserves transferred PL and all inherited feed kilograms');
set local role authenticated;
do $$ begin
 begin
  perform public.reconcile_nursery_store_costs('f8400000-0000-0000-0000-000000000001');
  raise exception 'FAILED: Authenticated caller can invoke internal financial repair';
 exception when insufficient_privilege then null; end;
end $$;

-- A source correction must remove costs from every downstream crop, including
-- treatments; historical outside snapshots must never come back through shares.
select public.save_pond_record_entries('f8300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','f8600000-0000-0000-0000-000000000001','date',current_date-3,'session',1,'name','Avanthi Feed 2',
 'quantity',50,'feed_product_id',:'catalog_feed','expected_revision',
 (select updated_at from public.pond_feed_entries where id='f8600000-0000-0000-0000-000000000001'))));
select public.save_pond_record_entries('f8300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','f8700000-0000-0000-0000-000000000001','date',current_date-3,'name','Shift Bio','quantity',1,
 'expected_revision',(select updated_at from public.pond_application_entries where id='f8700000-0000-0000-0000-000000000001'))));
select pg_temp.check_store_shift((select bool_and(feed_cost_rupees=0 and application_cost_rupees=0)
 from public.pond_nursery_transfer_allocations where transfer_id in
 ('f8800000-0000-0000-0000-000000000001','f8800000-0000-0000-0000-000000000002')),
 'Store-to-No source edits remove carried feed and treatment money throughout the transfer chain');
select pg_temp.check_store_shift((select feed_cost=0 and application_cost=0 from public.get_pond_cycle_financials(:'destination_c'::uuid)),
 'The final pond economics cannot retain outside prices after source corrections');
select pg_temp.check_store_shift((select inherited_feed_kg=20 from public.pond_nursery_transfers
 where id='f8800000-0000-0000-0000-000000000001') and
 (select inherited_feed_kg=10 from public.pond_nursery_transfers where id='f8800000-0000-0000-0000-000000000002'),
 'Changing only the source keeps biological feed history unchanged');

select public.save_pond_record_entries('f8300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','f8600000-0000-0000-0000-000000000001','date',current_date-3,'session',1,'name','Avanthi Feed 2',
 'quantity',50,'inventory_product_id',:'feed_item','expected_revision',
 (select updated_at from public.pond_feed_entries where id='f8600000-0000-0000-0000-000000000001'))));
select public.save_pond_record_entries('f8300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','f8700000-0000-0000-0000-000000000001','date',current_date-3,'name','Shift Bio','quantity',1,
 'inventory_product_id',:'bio_item','expected_revision',
 (select updated_at from public.pond_application_entries where id='f8700000-0000-0000-0000-000000000001'))));
select pg_temp.check_store_shift((select feed_cost_rupees=1000 and application_cost_rupees=10
 from public.pond_nursery_transfer_allocations where transfer_id='f8800000-0000-0000-0000-000000000001') and
 (select feed_cost_rupees=500 and application_cost_rupees=5 from public.pond_nursery_transfer_allocations
 where transfer_id='f8800000-0000-0000-0000-000000000002'),
 'Returning the source to Store restores actual receipt costs throughout the chain');
select pg_temp.check_store_shift((select feed_cost=500 and application_cost=5 and total_expenditure=629
 from public.get_pond_cycle_financials(:'destination_c'::uuid)),
 'Final pond economics uses restored Store costs and preserved setup shares');

-- Resolve the outside activities which actually preceded the transfers by
-- switching them to real available Store lots. New unknown source activities
-- after both shifting dates must not mark those earlier destinations unpriced.
select public.save_pond_record_entries('f8300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','f8600000-0000-0000-0000-000000000002','date',current_date-3,'session',2,'name','Avanthi Feed 2',
 'quantity',50,'inventory_product_id',:'feed_item','expected_revision',
 (select updated_at from public.pond_feed_entries where id='f8600000-0000-0000-0000-000000000002'))));
select public.save_pond_record_entries('f8300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','f8700000-0000-0000-0000-000000000002','date',current_date-3,'name','Shift Bio','quantity',1,
 'inventory_product_id',:'bio_item','expected_revision',
 (select updated_at from public.pond_application_entries where id='f8700000-0000-0000-0000-000000000002'))));
select public.save_pond_record_entries('f8300000-0000-0000-0000-000000000001',true,jsonb_build_array(jsonb_build_object(
 'id','f8600000-0000-0000-0000-000000000003','date',current_date,'session',1,
 'name','Outside feed after shifting','quantity',3)));
select public.save_pond_record_entries('f8300000-0000-0000-0000-000000000001',false,jsonb_build_array(jsonb_build_object(
 'id','f8700000-0000-0000-0000-000000000003','date',current_date,
 'name','Outside treatment after shifting','quantity',1)));
do $$ declare t record; h jsonb; begin
 for t in select destination_pond_id,destination_crop_id from public.pond_nursery_transfers
   where id in ('f8800000-0000-0000-0000-000000000001','f8800000-0000-0000-0000-000000000002')
 loop
  h:=public.get_pond_cycle_history(t.destination_pond_id,t.destination_crop_id);
  perform pg_temp.check_store_shift(not (h->'financials'->>'has_unpriced_feed')::boolean
    and not (h->'financials'->>'has_unpriced_applications')::boolean
    and (h->'financials'->>'costs_complete')::boolean,
    'Ancestor outside entries recorded after shifting do not invalidate earlier destination costs');
 end loop;
 perform pg_temp.check_store_shift((select count(*)=2 and bool_and(not (r->>'has_unpriced')::boolean)
   from jsonb_array_elements(public.get_store_batch_usage('f8200000-0000-0000-0000-000000000001')) r
   where r->>'pond_id' in (select destination_pond_id::text from public.pond_nursery_transfers
     where id in ('f8800000-0000-0000-0000-000000000001','f8800000-0000-0000-0000-000000000002'))),
   'Batch completeness respects each inherited transfer date');
end $$;
rollback;
