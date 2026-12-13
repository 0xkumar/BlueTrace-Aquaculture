\set ON_ERROR_STOP on
begin;
set local timezone='Asia/Kolkata';
create function pg_temp.assert_refinement(value boolean,label text) returns void
language plpgsql as $$ begin
  if value is distinct from true then raise exception 'FAILED: %',label; end if;
end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('e9100000-0000-0000-0000-000000000001','+919700009101','{"full_name":"Refinement owner"}'),
 ('e9100000-0000-0000-0000-000000000002','+919700009102','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('e9200000-0000-0000-0000-000000000001','Refinement farm','e9100000-0000-0000-0000-000000000001','Asia/Kolkata');
insert into public.feed_products(id,brand,product_name) values
 ('e9500000-0000-0000-0000-000000000001','Refinement','Feed');
insert into public.feed_prices(feed_product_id,price_per_kg,effective_from,created_by_admin) values
 ('e9500000-0000-0000-0000-000000000001',50,current_date-100,'e9100000-0000-0000-0000-000000000001');
insert into public.reference_shrimp_prices(species,count_value,price_per_kg,price_date,created_by)
 values('VANNAMEI',50,200,current_date,'e9100000-0000-0000-0000-000000000001');

create function pg_temp.refinement_pond(pond_id uuid,doc integer,opening numeric default 0)
returns uuid language plpgsql as $$ begin
  perform public.create_pond_with_initial_costs(jsonb_build_object(
    'id',pond_id,'farm_id','e9200000-0000-0000-0000-000000000001',
    'name','Pond '||right(pond_id::text,4),'species','VANNAMEI','check_tray_count',3,
    'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
  ),null,null);
  return public.create_pond_cycle(pond_id,gen_random_uuid(),100000,current_date-doc,
    date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',opening);
end $$;

select set_config('request.jwt.claim.sub','e9100000-0000-0000-0000-000000000001',true);
set local role authenticated;

-- DOC boundaries: the weight remains density-based throughout DOC30, even
-- when a count was entered, and DOC45 cannot fall back to modeled growth.
do $$ declare d integer; pid uuid; m record; w numeric; expected_b numeric; begin
  foreach d in array array[25,26,30,31,44,45] loop
    pid:=('e9300000-0000-0000-0000-'||lpad(d::text,12,'0'))::uuid;
    perform pg_temp.refinement_pond(pid,d);
    perform public.record_feed(pid,current_date-1,1,'e9500000-0000-0000-0000-000000000001',30);
    if d in (25,30) then
      insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
        values(pid,current_date,50,auth.uid());
    end if;
    select * into m from public.get_pond_operational_metrics(pid);
    select public.pond_insights_weight((95000/area_square_meters)::numeric,d)
      into w from public.ponds where id=pid;
    if d=45 then
      perform pg_temp.assert_refinement(m.estimated_biomass_kg is null and
        m.calculation_payload_json->>'average_body_weight_g' is null and
        m.calculation_payload_json->>'waiting_for'='COUNT','DOC45 requires count');
    else
      expected_b:=case when d=25 then 95000*w/1000
                       else 30/(public.pond_insights_feed_percent(w)/100) end;
      perform pg_temp.assert_refinement(
        abs((m.calculation_payload_json->>'average_body_weight_g')::numeric-w)<0.00000001 and
        m.estimated_biomass_kg=round(expected_b,3) and
        m.calculation_payload_json->>'method'=case when d=25 then 'DENSITY_DOC' else 'DENSITY_FEED' end,
        'Correct weight and biomass method at DOC'||d);
      if d=25 then
        perform pg_temp.assert_refinement(m.estimated_survival_percent=95,'DOC25 assumes95%');
      else
        perform pg_temp.assert_refinement(m.estimated_survival_percent<>95,
          'DOC'||d||' survival follows feed instead of fixed95%');
      end if;
    end if;
    if d in (31,44,45) then
      insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
        values(pid,current_date,50,auth.uid());
      select * into m from public.get_pond_operational_metrics(pid);
      perform pg_temp.assert_refinement(m.estimated_biomass_kg=round(30/(2.43/100),3) and
        (m.calculation_payload_json->>'average_body_weight_g')::numeric=20 and
        m.calculation_payload_json->>'method'='YESTERDAY_FEED',
        'Supplied count drives weight and feed biomass at DOC'||d);
    end if;
  end loop;
end $$;

-- Absence is not zero feeding, and DOC30 cannot bypass that requirement by
-- using a count. The density weight remains available while feed is missing.
select pg_temp.refinement_pond('e9300000-0000-0000-0000-000000000126',26);
select pg_temp.assert_refinement((select estimated_biomass_kg is null and
  estimated_survival_percent is null and
  (calculation_payload_json->>'average_body_weight_g')::numeric>0 and
  calculation_payload_json->>'waiting_for'='YESTERDAY_FEED'
  from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000126')),
  'Feed-based model explains missing yesterday feed instead of inventing95%');

-- A stale exact sample retains B, survival, FCR and calculation date as one
-- estimate. Total Feed still shows later feed recorded in this physical pond.
select pg_temp.refinement_pond('e9300000-0000-0000-0000-000000000060',60,1000);
select public.record_feed('e9300000-0000-0000-0000-000000000060',current_date-1,1,'e9500000-0000-0000-0000-000000000001',48.6);
select public.record_feed('e9300000-0000-0000-0000-000000000060',current_date,1,'e9500000-0000-0000-0000-000000000001',100);
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('e9300000-0000-0000-0000-000000000060',current_date-5,50,auth.uid());
select pg_temp.assert_refinement((select estimated_biomass_kg=2000 and
  estimated_survival_percent=100 and fcr=0.55
  from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000060')),
  'Five-day-old count stays fresh and FCR uses opening plus recorded current feed');

-- Advance the sample's age without changing the stored biological result.
-- This emulates the passage of one day within a deterministic SQL test.
reset role;
update public.count_samples set sample_date=current_date-6
 where pond_id='e9300000-0000-0000-0000-000000000060';
update public.pond_metric_snapshots m set calculation_payload_json=
  m.calculation_payload_json||jsonb_build_object(
    'count_sample_date',current_date-6,'basis_date',current_date-1,
    'fcr_basis_date',current_date-1)
 where m.pond_id='e9300000-0000-0000-0000-000000000060' and
       m.latest_count_sample_id is not null and m.estimated_biomass_kg=2000;
create temp table retained_estimate as select *
 from public.pond_metric_snapshots where pond_id='e9300000-0000-0000-0000-000000000060'
 and estimated_biomass_kg=2000 order by calculated_at desc,id desc limit 1;
grant select on retained_estimate to authenticated;
set local role authenticated;
select public.record_feed('e9300000-0000-0000-0000-000000000060',current_date,2,'e9500000-0000-0000-0000-000000000001',200);
select pg_temp.assert_refinement((select m.estimated_biomass_kg=r.estimated_biomass_kg and
  m.estimated_survival_percent=r.estimated_survival_percent and m.fcr=r.fcr and
  m.calculated_at=r.calculated_at and
  (m.calculation_payload_json->>'total_feed_kg')::numeric=1300 and
  (m.calculation_payload_json->>'fcr_frozen')::boolean
  from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000060') m
  cross join retained_estimate r),'Old count freezes FCR and biological basis while current feed advances');

-- A later waiting placeholder does not conceal the valid retained estimate.
reset role;
insert into public.pond_metric_snapshots(pond_id,calculated_at,latest_count_sample_id,calculation_payload_json)
select pond_id,clock_timestamp(),latest_count_sample_id,calculation_payload_json
 from retained_estimate;
set local role authenticated;
select pg_temp.assert_refinement((select fcr=0.55 and estimated_biomass_kg=2000
 from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000060')),
 'A waiting placeholder cannot hide a valid matching frozen result');
select pg_temp.assert_refinement(
  public.get_live_pond_stock_value('e9300000-0000-0000-0000-000000000060')=400000 and
  (select estimated_stock_value=400000 from public.get_pond_financials('e9300000-0000-0000-0000-000000000060')),
  'Stock valuation uses the same retained biomass behind a waiting placeholder');
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('e9300000-0000-0000-0000-000000000060',current_date,40,auth.uid());
select pg_temp.assert_refinement((select
  abs(estimated_biomass_kg-48.6/(public.pond_insights_feed_percent(25)/100))<0.001 and
  abs(fcr-1300/estimated_biomass_kg)<0.00001 and
  not (calculation_payload_json->>'fcr_frozen')::boolean and
  (calculation_payload_json->>'average_body_weight_g')::numeric=25
  from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000060')),
  'Updating count unfreezes biomass and FCR');

-- Reconstructing an old count cannot spread a newer bulk opening balance
-- backward over unknown historical days. A changed count value cannot reuse B.
select pg_temp.refinement_pond('e9300000-0000-0000-0000-000000000061',60,1000);
select public.record_feed('e9300000-0000-0000-0000-000000000061',current_date-7,1,'e9500000-0000-0000-0000-000000000001',24.3);
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('e9300000-0000-0000-0000-000000000061',current_date-6,50,auth.uid());
select pg_temp.assert_refinement((select estimated_biomass_kg=1000 and fcr is null and
  not (calculation_payload_json->>'fcr_feed_complete')::boolean and
  (calculation_payload_json->>'fcr_basis_date')::date=current_date-6
  from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000061')),
  'Historical reconstruction retains its real basis and cannot invent opening-feed FCR');
update public.count_samples set count_value=40
 where pond_id='e9300000-0000-0000-0000-000000000061';
select pg_temp.assert_refinement((select
  (calculation_payload_json->>'average_body_weight_g')::numeric=25 and
  abs(estimated_biomass_kg-24.3/(public.pond_insights_feed_percent(25)/100))<0.001 and fcr is null
  from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000061')),
  'Editing old count invalidates incompatible stored biomass');

-- Legacy snapshots predate the explicit count_updated_at metadata. They can
-- still be retained when untouched, but cannot outlive an edit away and back
-- to the original count value/date.
select pg_temp.refinement_pond('e9300000-0000-0000-0000-000000000064',60,1000);
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('e9300000-0000-0000-0000-000000000064',current_date-6,50,auth.uid());
reset role;
insert into public.pond_metric_snapshots(pond_id,calculated_at,latest_count_sample_id,
 estimated_biomass_kg,estimated_population,estimated_survival_percent,fcr,calculation_payload_json)
select pond_id,clock_timestamp(),id,2000,100000,100,0.55,jsonb_build_object(
  'method','YESTERDAY_FEED','count_value',count_value,'count_sample_date',sample_date,
  'average_body_weight_g',20,'total_stocked_pl',100000)
 from public.count_samples where pond_id='e9300000-0000-0000-0000-000000000064';
set local role authenticated;
select pg_temp.assert_refinement((select estimated_biomass_kg=2000 and fcr=0.55
 from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000064')),
 'Untouched legacy count snapshot remains usable with verified original stock');
reset role;
-- Emulate the older crop and pre-edit snapshot; the count's updated_at remains
-- the current transaction time, just as it will be after the following edits.
update public.pond_crop_cycles set created_at=now()-interval '1 day'
 where pond_id='e9300000-0000-0000-0000-000000000064';
update public.pond_metric_snapshots set calculated_at=now()-interval '1 hour'
 where pond_id='e9300000-0000-0000-0000-000000000064' and estimated_biomass_kg=2000;
set local role authenticated;
update public.count_samples set count_value=40
 where pond_id='e9300000-0000-0000-0000-000000000064';
update public.count_samples set count_value=50
 where pond_id='e9300000-0000-0000-0000-000000000064';
select pg_temp.assert_refinement((select estimated_biomass_kg is null and fcr is null
 from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000064')),
 'Editing a legacy count away and back cannot resurrect a pre-edit estimate');

-- Nursery shift: remaining stock drives source density, original stock is
-- preserved, destination uses its own area and physical-arrival feed records.
select pg_temp.refinement_pond('e9300000-0000-0000-0000-000000000020',20);
select public.shift_nursery_crop('e9400000-0000-0000-0000-000000000001',
 'e9300000-0000-0000-0000-000000000020',null,jsonb_build_object(
 'name','First child','check_tray_count',2,'boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81.002,16],[81.0025,16],[81.0025,16.0005],[81.002,16]]]}'::jsonb
 ),20000,current_date-2) as child_pond \gset
select pg_temp.assert_refinement((select
  (calculation_payload_json->>'total_stocked_pl')::bigint=100000 and
  (calculation_payload_json->>'available_pl')::bigint=80000 and
  (calculation_payload_json->>'shifted_pl')::bigint=20000 and
  estimated_population=76000 and estimated_survival_percent=95 and
  abs((calculation_payload_json->>'average_body_weight_g')::numeric-
      public.pond_insights_weight((76000/p.area_square_meters)::numeric,20))<0.00000001
  from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000020') m
  cross join public.ponds p where p.id='e9300000-0000-0000-0000-000000000020'),
  'Transferred PL reduces available density without mortality or altering original stock');
select pg_temp.assert_refinement((select estimated_population=19000 and
  estimated_survival_percent=95 and (calculation_payload_json->>'doc')::integer=20 and
  (calculation_payload_json->>'available_pl')::bigint=20000 and
  (calculation_payload_json->>'total_feed_complete')::boolean and
  abs((calculation_payload_json->>'average_body_weight_g')::numeric-
      public.pond_insights_weight((19000/p.area_square_meters)::numeric,20))<0.00000001
  from public.get_pond_operational_metrics(:'child_pond'::uuid) m
  cross join public.ponds p where p.id=:'child_pond'::uuid),
  'Destination preserves DOC with transferred PL and its own mapped density');
select public.shift_nursery_crop('e9400000-0000-0000-0000-000000000002',
 'e9300000-0000-0000-0000-000000000020',null,jsonb_build_object(
 'name','Second child','check_tray_count',2,'boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81.003,16],[81.0035,16],[81.0035,16.0005],[81.003,16]]]}'::jsonb
 ),10000,current_date-1);
select pg_temp.assert_refinement((select
  (calculation_payload_json->>'available_pl')::bigint=70000 and
  (calculation_payload_json->>'shifted_pl')::bigint=30000 and
  estimated_population=66500 and estimated_survival_percent=95
  from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000020')),
  'Multiple outward shifts reduce source once each');

select pg_temp.refinement_pond('e9300000-0000-0000-0000-000000000032',31);
select public.record_feed('e9300000-0000-0000-0000-000000000032',current_date-3,1,'e9500000-0000-0000-0000-000000000001',100);
select public.shift_nursery_crop('e9400000-0000-0000-0000-000000000003',
 'e9300000-0000-0000-0000-000000000032',null,jsonb_build_object(
 'name','Feed child','check_tray_count',2,'boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81.004,16],[81.0045,16],[81.0045,16.0005],[81.004,16]]]}'::jsonb
 ),20000,current_date-2) as feed_child \gset
select public.record_feed('e9300000-0000-0000-0000-000000000032',current_date-1,1,'e9500000-0000-0000-0000-000000000001',40);
select public.record_feed(:'feed_child'::uuid,current_date-1,1,'e9500000-0000-0000-0000-000000000001',10);
select public.record_feed(:'feed_child'::uuid,current_date,1,'e9500000-0000-0000-0000-000000000001',3);
select pg_temp.assert_refinement((select average_daily_feed_kg=10 and
  (calculation_payload_json->>'doc')::integer=31 and
  (calculation_payload_json->>'total_feed_kg')::numeric=13 and
  (calculation_payload_json->>'total_feed_complete')::boolean and
  fcr is not null and abs(fcr-13/estimated_biomass_kg)<0.00001 and
  calculation_payload_json->>'method'='DENSITY_FEED'
  from public.get_pond_operational_metrics(:'feed_child'::uuid)),
  'Backdated destination uses own daily feed and complete13kg total, excluding source carryover');

-- A stale count taken on physical arrival can use that pond's arrival-day
-- feed as the first eligible historical feeding day, with next-day basis.
select pg_temp.refinement_pond('e9300000-0000-0000-0000-000000000065',60,1000);
select public.shift_nursery_crop('e9400000-0000-0000-0000-000000000005',
 'e9300000-0000-0000-0000-000000000065',null,jsonb_build_object(
 'name','Arrival sample child','check_tray_count',2,'boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81.006,16],[81.0065,16],[81.0065,16.0005],[81.006,16]]]}'::jsonb
 ),20000,current_date-6) as arrival_child \gset
select public.record_feed(:'arrival_child'::uuid,current_date-6,1,'e9500000-0000-0000-0000-000000000001',24.3);
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values(:'arrival_child'::uuid,current_date-6,50,auth.uid());
select pg_temp.assert_refinement((select estimated_biomass_kg=1000 and fcr=0.0243 and
  (calculation_payload_json->>'feed_date')::date=current_date-6 and
  (calculation_payload_json->>'basis_date')::date=current_date-5 and
  (calculation_payload_json->>'fcr_basis_date')::date=current_date-5
  from public.get_pond_operational_metrics(:'arrival_child'::uuid)),
  'Old arrival-day count reconstructs with arrival-day feed and next-day historical basis');

-- A stock change invalidates frozen source biomass as well as its FCR. The
-- next eligible feed day, not pre-transfer feed, can establish a new basis.
select pg_temp.refinement_pond('e9300000-0000-0000-0000-000000000062',60,1000);
select public.record_feed('e9300000-0000-0000-0000-000000000062',current_date-1,1,'e9500000-0000-0000-0000-000000000001',48.6);
insert into public.count_samples(pond_id,sample_date,count_value,entered_by)
 values('e9300000-0000-0000-0000-000000000062',current_date-2,50,auth.uid());
reset role;
update public.count_samples set sample_date=current_date-6
 where pond_id='e9300000-0000-0000-0000-000000000062';
update public.pond_metric_snapshots m set calculation_payload_json=
 m.calculation_payload_json||jsonb_build_object('count_sample_date',current_date-6)
 where m.pond_id='e9300000-0000-0000-0000-000000000062' and m.estimated_biomass_kg=2000;
set local role authenticated;
select public.shift_nursery_crop('e9400000-0000-0000-0000-000000000004',
 'e9300000-0000-0000-0000-000000000062',null,jsonb_build_object(
 'name','Stale source child','check_tray_count',2,'boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81.005,16],[81.0055,16],[81.0055,16.0005],[81.005,16]]]}'::jsonb
 ),20000,current_date);
select pg_temp.assert_refinement((select estimated_biomass_kg is null and fcr is null and
  (calculation_payload_json->>'average_body_weight_g')::numeric=20 and
  (calculation_payload_json->>'available_pl')::bigint=80000
  from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000062')),
  'Source transfer cannot reuse pre-transfer stale biomass or previous-day population');

select set_config('request.jwt.claim.sub','e9100000-0000-0000-0000-000000000002',true);
do $$ begin
  begin
    perform * from public.get_pond_operational_metrics('e9300000-0000-0000-0000-000000000060');
    raise exception 'Foreign pond was readable';
  exception when insufficient_privilege then null; end;
  begin
    perform * from public.pond_insights_total_feed('e9300000-0000-0000-0000-000000000060',current_date);
    raise exception 'Foreign feed was readable';
  exception when insufficient_privilege then null; end;
  begin
    perform public.get_live_pond_stock_value('e9300000-0000-0000-0000-000000000060');
    raise exception 'Foreign valuation was readable';
  exception when insufficient_privilege then null; end;
end $$;
rollback;
