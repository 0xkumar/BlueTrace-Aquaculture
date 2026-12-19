\set ON_ERROR_STOP on
-- Current mobile contracts, with synthetic data and no retired feed APIs.
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_core(ok boolean, label text) returns void
language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,phone_confirmed_at,raw_user_meta_data) values
 ('cf100000-0000-4000-8000-000000000001','+919700019901',now(),'{"full_name":"Core owner"}'),
 ('cf100000-0000-4000-8000-000000000002','+919700019902',now(),'{"full_name":"Other owner"}');
select set_config('request.jwt.claim.sub','cf100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select public.create_farm_workspace('Core farm A','Coast','cf200000-0000-4000-8000-000000000001');
select public.create_farm_workspace('Core farm B','Coast','cf200000-0000-4000-8000-000000000002');
do $$
declare src uuid; dst uuid; other uuid; crop uuid; feed uuid; entry uuid:=gen_random_uuid();
 feed_receipt uuid:=gen_random_uuid(); unused_receipt uuid:=gen_random_uuid();
 payload jsonb; metrics record; farms jsonb; before_count bigint;
begin
 src:=public.create_pond_with_initial_costs(jsonb_build_object(
  'farm_id','cf200000-0000-4000-8000-000000000001','name','Pond 1',
  'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet',
  'location_text','Near inlet'),null,null);
 dst:=public.create_pond_with_initial_costs(jsonb_build_object(
  'farm_id','cf200000-0000-4000-8000-000000000001','name','Pond 2',
  'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
 other:=public.create_pond_with_initial_costs(jsonb_build_object(
  'farm_id','cf200000-0000-4000-8000-000000000002','name','Pond 1',
  'species','VANNAMEI','area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
 select count(*) into before_count from public.ponds;
 crop:=gen_random_uuid();
 perform public.start_pond_crop(src,crop,500000,current_date-85,
  date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',0,false,'Core crop');
 perform public.start_pond_crop(src,crop,500000,current_date-85,
  date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',0,false,'Core crop');
 perform pg_temp.check_core((select count(*)=before_count from public.ponds)
  and (select count(*)=1 from public.pond_crop_cycles where pond_id=src),
  'Start Cycle and its retry reuse the physical pond and create one crop');
 perform pg_temp.check_core((select location_text='Near inlet' from public.ponds where id=src),
  'Starting a crop preserves optional pond location');
 feed:=public.add_store_purchase(feed_receipt,'cf200000-0000-4000-8000-000000000001',
  'Feed','Core feed','Core feed',2,10,'bags',25,'bags',2500,'2',current_date-90);
 perform public.add_store_purchase(unused_receipt,'cf200000-0000-4000-8000-000000000001',
  'Minerals','Core mineral',null,null,10,'kg',1,'packets',100,null,current_date);
 perform public.edit_inventory_purchase(gen_random_uuid(),'cf200000-0000-4000-8000-000000000001',
  unused_receipt,10,'kg',100,current_date,0,
  jsonb_build_object('category','Minerals','name','Core mineral','package_weight',2,'package_unit','packets'));
 perform pg_temp.check_core((select r.quantity=10 and r.total_cost=100 and p.package_weight=2
  from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id where r.id=unused_receipt),
  'Owner can correct an entirely unused purchase without changing its saved quantity or total');
 payload:=jsonb_build_array(jsonb_build_object('id',entry,'date',current_date,
  'session',1,'name','Feed 1','quantity',40,'inventory_product_id',feed));
 perform public.save_pond_record_entries(src,true,payload);
 begin
  perform public.edit_inventory_purchase(gen_random_uuid(),'cf200000-0000-4000-8000-000000000001',
   feed_receipt,250,'kg',null,current_date-90,0,
   jsonb_build_object('category','Feed','name','Core feed','brand','Core feed','feed_code','3',
    'package_weight',25,'package_unit','bags'));
  raise exception 'FAILED: used purchase product correction accepted';
 exception when sqlstate '22023' then
  if sqlerrm<>'Product details can change only while this purchase is completely unused' then raise; end if;
 end;
 perform public.save_pond_record_entries(src,true,payload);
 perform pg_temp.check_core((select count(*)=1 and sum(quantity_kg)=40
  from public.pond_feed_entries where pond_id=src), 'Feed retries cannot duplicate a record');
 payload:=jsonb_build_array((payload->0)||jsonb_build_object('quantity',50,
  'expected_revision',(select updated_at from public.pond_feed_entries where id=entry)));
 perform public.save_pond_record_entries(src,true,payload);
 farms:=public.get_farm_overview_inputs('cf200000-0000-4000-8000-000000000001');
 perform pg_temp.check_core(jsonb_array_length(farms)=1
  and (farms->0->>'total_feed_kg')::numeric=50,
  'Farm Overview has total feed before biology or sampling is available');
 perform pg_temp.check_core(public.get_farm_overview_inputs('cf200000-0000-4000-8000-000000000002')='[]'::jsonb,
  'Second farm totals do not include first farm feed');
 perform public.save_sampling_observation(src,gen_random_uuid(),current_date,50,'Healthy',null);
 select * into metrics from public.get_pond_operational_metrics(src);
 perform pg_temp.check_core(metrics.estimated_biomass_kg>0 and metrics.estimated_population>0
  and metrics.estimated_survival_percent>0 and metrics.fcr is not null
  and (metrics.calculation_payload_json->>'total_feed_kg')::numeric=50,
  'Today count and feed yield biomass, survival and FCR with complete opening feed');
 perform public.save_other_expense_inputs(src,crop,current_date,
  jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'type','Labour','amount',150)));
 perform pg_temp.check_core((select total_expenditure=5150 from public.get_pond_cycle_financials(src)),
  'Financials use the saved Store cost plus recorded expenses');
 perform public.shift_nursery_crop_with_measurements(gen_random_uuid(),src,dst,100000,current_date,250,2.5,'g');
 perform pg_temp.check_core((select count(*)=before_count from public.ponds)
  and (select count(*)=1 from public.pond_crop_cycles where pond_id=dst),
  'Nursery shifting starts the selected destination without cloning it');
 farms:=public.get_farm_overview_inputs('cf200000-0000-4000-8000-000000000001');
 perform pg_temp.check_core(jsonb_array_length(farms)=2
  and (select sum((row->>'total_feed_kg')::numeric)=50 from jsonb_array_elements(farms) row),
  'Farm feed stays conserved across nursery source and destination');
 perform pg_temp.check_core((select sum(f.total_expenditure)=5150
  from unnest(array[src,dst]) pond cross join lateral public.get_pond_cycle_financials(pond) f),
  'Nursery expense allocations conserve total farm expenditure');
 perform pg_temp.check_core((public.get_farm_report_cycles('cf200000-0000-4000-8000-000000000001')->'farm'->>'id')=
  'cf200000-0000-4000-8000-000000000001','Report path retains the requested farm');
 perform set_config('test.core.source',src::text,true);
end $$;
select set_config('request.jwt.claim.sub','cf100000-0000-4000-8000-000000000002',true);
do $$ begin
 begin
  perform public.get_farm_overview_inputs('cf200000-0000-4000-8000-000000000001');
  raise exception 'FAILED: foreign farm totals readable';
 exception when insufficient_privilege then null; end;
 begin
  perform public.get_pond_operational_metrics(current_setting('test.core.source')::uuid);
  raise exception 'FAILED: foreign pond metrics readable';
 exception when insufficient_privilege then null; end;
 begin
  perform public.get_pond_activity('cf200000-0000-4000-8000-000000000001');
  raise exception 'FAILED: foreign pond activity readable';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
\echo Current mobile core workflow checks passed.
