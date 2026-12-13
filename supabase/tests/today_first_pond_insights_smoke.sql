\set ON_ERROR_STOP on
begin;
set local time zone 'Asia/Kolkata';
create function pg_temp.check_today_feed(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('f9100000-0000-0000-0000-000000000001','+919700009911','{"full_name":"Today feed owner"}'),
 ('f9100000-0000-0000-0000-000000000002','+919700009912','{"full_name":"Other today feed owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('f9200000-0000-0000-0000-000000000001','Today feed farm','f9100000-0000-0000-0000-000000000001','Asia/Kolkata');
insert into public.feed_products(id,brand,product_name,species_scope,active) values
 ('f9500000-0000-0000-0000-000000000001','Today feed','Outside feed','VANNAMEI',true);

create function pg_temp.today_feed_pond(p_id uuid,p_opening numeric default 1000)
returns uuid language plpgsql as $$ begin
 perform public.create_pond_with_initial_costs(jsonb_build_object(
  'id',p_id,'farm_id','f9200000-0000-0000-0000-000000000001','name','Today pond '||right(p_id::text,4),
  'species','VANNAMEI','boundary_geojson',
  '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
 ),null,null);
 return public.create_pond_cycle(p_id,gen_random_uuid(),125000,current_date-87,
  date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',p_opening);
end $$;
create function pg_temp.add_today_test_feed(p_pond uuid,p_day date,p_session integer,p_kg numeric)
returns uuid language plpgsql as $$ declare entry_id uuid:=gen_random_uuid(); begin
 perform public.save_pond_record_entries(p_pond,true,jsonb_build_array(jsonb_build_object(
  'id',entry_id,'date',p_day,'session',p_session,'name','Today feed Outside feed',
  'quantity',p_kg,'feed_product_id','f9500000-0000-0000-0000-000000000001')));
 return entry_id;
end $$;
select set_config('request.jwt.claim.sub','f9100000-0000-0000-0000-000000000001',true);
set local role authenticated;

-- The farmer has a current 50-count sample (20g) at DOC87. Outside feed has no
-- Store cost but remains a valid biological quantity. At 20g the rate is2.43%.
select pg_temp.today_feed_pond('f9300000-0000-0000-0000-000000000001');
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('f9300000-0000-0000-0000-000000000001',current_date,50,auth.uid());
select pg_temp.add_today_test_feed('f9300000-0000-0000-0000-000000000001',current_date-1,1,24.3);
select pg_temp.add_today_test_feed('f9300000-0000-0000-0000-000000000001',current_date,1,24.3) today_one \gset
select pg_temp.add_today_test_feed('f9300000-0000-0000-0000-000000000001',current_date,2,24.3) today_two \gset
select pg_temp.check_today_feed((select estimated_biomass_kg=2000 and estimated_population=100000
 and estimated_survival_percent=80 and average_daily_feed_kg=48.6
 and (calculation_payload_json->>'doc')::integer=87
 and (calculation_payload_json->>'average_body_weight_g')::numeric=20
 and (calculation_payload_json->>'feed_date')::date=current_date
 and (calculation_payload_json->>'total_feed_kg')::numeric=1048.6
 and (calculation_payload_json->>'total_feed_complete')::boolean
 and abs(fcr-(1048.6/2000))<0.00000001
 from public.get_pond_operational_metrics('f9300000-0000-0000-0000-000000000001')),
 'DOC87 current count uses the sum of today sessions, not yesterday or a two-day average, and provides FCR');
select pg_temp.check_today_feed((select feed_cost=0 from public.get_pond_cycle_financials('f9300000-0000-0000-0000-000000000001')),
 'Outside feed kilograms inform biology without assigning any economic price');

-- Another pond, a trusted imported future row and a same-day record belonging
-- to a closed crop must not enter the current crop's daily or cumulative total.
select pg_temp.today_feed_pond('f9300000-0000-0000-0000-000000000002');
select pg_temp.add_today_test_feed('f9300000-0000-0000-0000-000000000002',current_date,1,999);
reset role;
select coalesce(current_setting('aqualedger.inline_record_write',true),'') as fixture_previous_inline,
 coalesce(current_setting('aqualedger.inventory_write',true),'') as fixture_previous_inventory \gset
select set_config('aqualedger.inline_record_write','yes',true),set_config('aqualedger.inventory_write','yes',true);
insert into public.pond_crop_cycles(id,pond_id,species,stocking_date,closed_at,check_tray_count)
 values('f9400000-0000-0000-0000-000000000099','f9300000-0000-0000-0000-000000000001',
 'VANNAMEI',current_date-100,now(),3);
insert into public.pond_feed_entries(pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,cost_snapshot,entered_by)
 values('f9300000-0000-0000-0000-000000000001',current_date+1,1,
 'f9500000-0000-0000-0000-000000000001',500,null,null,'f9100000-0000-0000-0000-000000000001');
insert into public.pond_feed_entries(id,pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,cost_snapshot,entered_by)
 values('f9700000-0000-0000-0000-000000000001','f9300000-0000-0000-0000-000000000001',current_date,3,
 'f9500000-0000-0000-0000-000000000001',750,null,null,'f9100000-0000-0000-0000-000000000001');
update public.pond_cycle_record_links set crop_id='f9400000-0000-0000-0000-000000000099'
 where source_table='pond_feed_entries' and record_id='f9700000-0000-0000-0000-000000000001';
select set_config('aqualedger.inline_record_write',:'fixture_previous_inline',true),
 set_config('aqualedger.inventory_write',:'fixture_previous_inventory',true);
set local role authenticated;
select pg_temp.check_today_feed((select estimated_biomass_kg=2000 and average_daily_feed_kg=48.6
 and (calculation_payload_json->>'total_feed_kg')::numeric=1048.6
 from public.get_pond_operational_metrics('f9300000-0000-0000-0000-000000000001')),
 'Future, other-pond and previous-cycle feed cannot affect today biology or cumulative FCR feed');

select public.delete_pond_record_entry('f9300000-0000-0000-0000-000000000001',true,:'today_one'::uuid,
 (select updated_at from public.pond_feed_entries where id=:'today_one'));
select public.delete_pond_record_entry('f9300000-0000-0000-0000-000000000001',true,:'today_two'::uuid,
 (select updated_at from public.pond_feed_entries where id=:'today_two'));
select pg_temp.check_today_feed((select estimated_biomass_kg=1000 and estimated_population=50000
 and estimated_survival_percent=40 and average_daily_feed_kg=24.3
 and (calculation_payload_json->>'feed_date')::date=current_date-1 and fcr=1
 from public.get_pond_operational_metrics('f9300000-0000-0000-0000-000000000001')),
 'When today has no recorded feed, yesterday alone supplies biomass and survival');

-- A legacy crop with unknown opening feed can still estimate current biomass;
-- its cumulative feed denominator is incomplete, so FCR remains unavailable.
select pg_temp.today_feed_pond('f9300000-0000-0000-0000-000000000003') unknown_crop \gset
reset role;
update public.pond_crop_cycles set previous_feed_kg=null,previous_feed_through=null where id=:'unknown_crop';
set local role authenticated;
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('f9300000-0000-0000-0000-000000000003',current_date,50,auth.uid());
select pg_temp.add_today_test_feed('f9300000-0000-0000-0000-000000000003',current_date,1,24.3);
select pg_temp.check_today_feed((select estimated_biomass_kg=1000 and estimated_survival_percent=40
 and fcr is null and not (calculation_payload_json->>'total_feed_complete')::boolean
 from public.get_pond_operational_metrics('f9300000-0000-0000-0000-000000000003')),
 'Unknown opening feed suppresses only FCR, preserving valid current biomass and survival');

-- Recorded fasting is an explicit zero for today; a positive yesterday total
-- must not replace that known zero. Missing biomass and zero biomass differ.
select pg_temp.today_feed_pond('f9300000-0000-0000-0000-000000000004');
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('f9300000-0000-0000-0000-000000000004',current_date,50,auth.uid());
select pg_temp.add_today_test_feed('f9300000-0000-0000-0000-000000000004',current_date-1,1,48.6);
insert into public.pond_feed_day_details(pond_id,feed_date,feeding_time,fasting,notes,entered_by)
 values('f9300000-0000-0000-0000-000000000004',current_date,'08:00',true,'Recorded fasting',auth.uid());
select pg_temp.check_today_feed((select estimated_biomass_kg=0 and estimated_population=0
 and estimated_survival_percent=0 and average_daily_feed_kg=0 and fcr is null
 and (calculation_payload_json->>'feed_date')::date=current_date
 from public.get_pond_operational_metrics('f9300000-0000-0000-0000-000000000004')),
 'Today fasting wins over yesterday positive feed and gives zero biomass/survival without division-by-zero FCR');

-- Feed before an outward shift represents the old population. Immediately
-- after shifting today, yesterday is ineligible until an eligible day is fed.
select pg_temp.today_feed_pond('f9300000-0000-0000-0000-000000000005');
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('f9300000-0000-0000-0000-000000000005',current_date,50,auth.uid());
select pg_temp.add_today_test_feed('f9300000-0000-0000-0000-000000000005',current_date-1,1,48.6);
select public.shift_nursery_crop('f9600000-0000-0000-0000-000000000001','f9300000-0000-0000-0000-000000000005',null,
 jsonb_build_object('name','Today shift destination','check_tray_count',2,
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81.02,16],[81.021,16],[81.021,16.001],[81.02,16]]]}'::jsonb),25000,current_date);
select pg_temp.check_today_feed((select estimated_biomass_kg is null and estimated_survival_percent is null
 and (calculation_payload_json->>'average_body_weight_g')::numeric=20
 and (calculation_payload_json->>'feed_valid_from')::date=current_date
 from public.get_pond_operational_metrics('f9300000-0000-0000-0000-000000000005')),
 'Yesterday feed before the latest shift cannot estimate the smaller source population');
select pg_temp.add_today_test_feed('f9300000-0000-0000-0000-000000000005',current_date,1,24.3);
select pg_temp.check_today_feed((select estimated_biomass_kg=1000 and estimated_survival_percent=50
 and (calculation_payload_json->>'available_pl')::bigint=100000
 and (calculation_payload_json->>'feed_date')::date=current_date
 from public.get_pond_operational_metrics('f9300000-0000-0000-0000-000000000005')),
 'Eligible today feed restores source estimates using remaining PL after transfer');

-- The existing stale-count exception retains its dated estimate and FCR.
select pg_temp.today_feed_pond('f9300000-0000-0000-0000-000000000006') stale_crop \gset
reset role;
update public.pond_crop_cycles set previous_feed_through=current_date-8 where id=:'stale_crop';
set local role authenticated;
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('f9300000-0000-0000-0000-000000000006',current_date-6,50,auth.uid());
select pg_temp.add_today_test_feed('f9300000-0000-0000-0000-000000000006',current_date-7,1,24.3);
select pg_temp.check_today_feed((select estimated_biomass_kg=1000 and fcr=1.0243
 and (calculation_payload_json->>'basis_date')::date=current_date-6
 and (calculation_payload_json->>'fcr_frozen')::boolean
 from public.get_pond_operational_metrics('f9300000-0000-0000-0000-000000000006')),
 'Count older than five days retains historical prior-day reconstruction and frozen FCR');
select pg_temp.add_today_test_feed('f9300000-0000-0000-0000-000000000006',current_date,1,97.2);
select pg_temp.check_today_feed((select estimated_biomass_kg=1000 and fcr=1.0243 and average_daily_feed_kg=24.3
 and (calculation_payload_json->>'feed_date')::date=current_date-7
 and (calculation_payload_json->>'basis_date')::date=current_date-6
 and (calculation_payload_json->>'fcr_frozen')::boolean
 from public.get_pond_operational_metrics('f9300000-0000-0000-0000-000000000006')),
 'Adding today feed cannot replace the valid dated estimate while the count remains stale');

select set_config('request.jwt.claim.sub','f9100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform * from public.get_pond_operational_metrics('f9300000-0000-0000-0000-000000000001');
  raise exception 'FAILED: Foreign owner received pond insights';
 exception when insufficient_privilege then null; end;
end $$;
rollback;
