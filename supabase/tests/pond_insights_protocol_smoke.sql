\set ON_ERROR_STOP on
begin;
set local timezone='Asia/Kolkata';
create function pg_temp.assert_protocol(value boolean, label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;

select pg_temp.assert_protocol(abs(public.pond_insights_weight(8,30)-4.576747459085413)<0.00000001,'Density 8, day 30 matches supplied example');
select pg_temp.assert_protocol(public.pond_insights_weight(8,0)=0.01,'Stocking day is model day 0');
select pg_temp.assert_protocol(public.pond_insights_feed_percent(10)=3.33,'Owner weight feed chart');
select pg_temp.assert_protocol(public.pond_insights_feed_percent(0.01)=184.95,'Owner early rates above 100 are preserved');
select pg_temp.assert_protocol(public.pond_insights_feed_percent(3.51)=5.89,'Owner chart discontinuity is preserved');
select pg_temp.assert_protocol(public.pond_insights_weight(301,30) is null,'Unsupported density is not clamped');
select pg_temp.assert_protocol(abs(public.pond_insights_weight(125,75)-10.000459)<0.00000001,'125 per m² reaches 10g on DOC75');
select pg_temp.assert_protocol(abs(public.pond_insights_weight(168.75,80)-10.000459)<0.00000001,'Quarter extension reaches 10g on DOC80');
select pg_temp.assert_protocol(abs(public.pond_insights_weight(212.5,85)-10.000459)<0.00000001,'Midpoint extension reaches 10g on DOC85');
select pg_temp.assert_protocol(abs(public.pond_insights_weight(256.25,90)-10.000459)<0.00000001,'Three-quarter extension reaches 10g on DOC90');
select pg_temp.assert_protocol(abs(public.pond_insights_weight(300,95)-10.000459)<0.00000001,'300 per m² reaches 10g on DOC95');

insert into auth.users(id,phone,raw_user_meta_data) values
 ('e8100000-0000-0000-0000-000000000001','+919700008101','{"full_name":"Protocol owner"}'),
 ('e8100000-0000-0000-0000-000000000002','+919700008102','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('e8200000-0000-0000-0000-000000000001','Protocol Farm','e8100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','e8100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','e8300000-0000-0000-0000-000000000001','farm_id','e8200000-0000-0000-0000-000000000001',
 'name','Stocked today','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
),null,null);
select public.create_pond_cycle('e8300000-0000-0000-0000-000000000001','e8400000-0000-0000-0000-000000000001',125000,current_date,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',null);
select pg_temp.assert_protocol((select registration_kind='SAME_DAY' from public.pond_crop_cycles where id='e8400000-0000-0000-0000-000000000001'),'Same-day registration is Case 1');
select pg_temp.assert_protocol((select (calculation_payload_json->>'doc')::int=0 and estimated_biomass_kg=1.188 and estimated_population=118750 and estimated_survival_percent=95 and (calculation_payload_json->>'total_stocked_pl')::int=125000 from public.get_pond_operational_metrics('e8300000-0000-0000-0000-000000000001')),'DOC0 uses assumed 95 percent survival without changing stocked PL (kg stored to three decimals)');

-- Registration yesterday needs no opening balance; two days ago requires one.
do $$ declare delay integer; pond_id uuid; crop_id uuid; begin
  for delay in 1..2 loop
    pond_id:=('e8300000-0000-0000-0000-'||lpad((delay+2)::text,12,'0'))::uuid;
    crop_id:=('e8400000-0000-0000-0000-'||lpad((delay+2)::text,12,'0'))::uuid;
    perform public.create_pond_with_initial_costs(jsonb_build_object(
      'id',pond_id,'farm_id','e8200000-0000-0000-0000-000000000001',
      'name','Delay '||delay,'species','VANNAMEI','boundary_geojson',
      '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
    ),null,null);
    if delay=2 then
      begin
        perform public.create_pond_cycle(pond_id,crop_id,200000,current_date-delay,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',null);
        raise exception 'Two-day delay accepted missing previous feed';
      exception when sqlstate '22023' then null; end;
    end if;
    perform public.create_pond_cycle(pond_id,crop_id,200000,current_date-delay,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',case when delay=2 then 0 else null end);
    perform pg_temp.assert_protocol((select complete and total_kg=0 from public.pond_insights_total_feed(pond_id,current_date)),'Feed total complete at registration delay '||delay);
  end loop;
end $$;

-- At DOC30, both the modeled weight's density and biomass use 95% of PL.
reset role;
update public.ponds set stocking_date=current_date-30 where id='e8300000-0000-0000-0000-000000000004';
set local role authenticated;
with expected as (
  select public.pond_insights_weight((190000/area_square_meters)::numeric,30) as weight
  from public.ponds where id='e8300000-0000-0000-0000-000000000004'
)
select pg_temp.assert_protocol((select abs((m.calculation_payload_json->>'average_body_weight_g')::numeric-e.weight)<0.00000001 and m.estimated_biomass_kg=round(190000*e.weight/1000,3) and m.estimated_population=190000 and m.estimated_survival_percent=95 from expected e cross join public.get_pond_operational_metrics('e8300000-0000-0000-0000-000000000004') m),'Early density and biomass use 95 percent PL with mapped pond area');

select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','e8300000-0000-0000-0000-000000000002','farm_id','e8200000-0000-0000-0000-000000000001',
 'name','Running culture','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
),null,null);
do $$ begin
  begin
    perform public.create_pond_cycle('e8300000-0000-0000-0000-000000000002','e8400000-0000-0000-0000-000000000002',125000,current_date-45,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',null);
    raise exception 'Missing previous feed was accepted';
  exception when sqlstate '22023' then null;
  end;
end $$;
select public.create_pond_cycle('e8300000-0000-0000-0000-000000000002','e8400000-0000-0000-0000-000000000002',125000,current_date-45,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',1000);
select public.create_pond_cycle('e8300000-0000-0000-0000-000000000002','e8400000-0000-0000-0000-000000000002',125000,current_date-45,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',1000);
select pg_temp.assert_protocol((select registration_kind='EXISTING_CROP' and previous_feed_kg=1000 and previous_feed_through=current_date-1 from public.pond_crop_cycles where id='e8400000-0000-0000-0000-000000000002'),'Case 2 stores previous feed once with cutoff');
insert into public.count_samples(pond_id,sample_date,count_value,entered_by) values
 ('e8300000-0000-0000-0000-000000000002',current_date-12,62.5,auth.uid()),
 ('e8300000-0000-0000-0000-000000000002',current_date-2,50,auth.uid());
reset role;
insert into public.feed_products(id,brand,product_name) values ('e8500000-0000-0000-0000-000000000001','Protocol','Feed');
insert into public.feed_prices(feed_product_id,price_per_kg,effective_from,created_by_admin) values ('e8500000-0000-0000-0000-000000000001',50,current_date-100,'e8100000-0000-0000-0000-000000000001');
set local role authenticated;
select public.record_feed('e8300000-0000-0000-0000-000000000002',current_date-1,1,'e8500000-0000-0000-0000-000000000001',48.6);
select public.record_feed('e8300000-0000-0000-0000-000000000002',current_date,1,'e8500000-0000-0000-0000-000000000001',100);
select pg_temp.assert_protocol((select estimated_biomass_kg=2000 and estimated_survival_percent=80 and fcr=0.55 and (calculation_payload_json->>'total_feed_kg')::numeric=1100 and daily_growth_g=0.4 and weekly_growth_g=2.8 from public.get_pond_operational_metrics('e8300000-0000-0000-0000-000000000002')),'Yesterday derives biomass; previous plus current feed determines FCR without double counting');

-- A legitimate existing result remains visible when its count becomes older.
reset role;
update public.count_samples set sample_date=current_date-6 where pond_id='e8300000-0000-0000-0000-000000000002' and count_value=50;
insert into public.pond_metric_snapshots(pond_id,calculated_at,latest_count_sample_id,estimated_biomass_kg,estimated_population,estimated_survival_percent,calculation_payload_json)
select 'e8300000-0000-0000-0000-000000000002',clock_timestamp(),id,2000,100000,80,jsonb_build_object('method','YESTERDAY_FEED','average_body_weight_g',20,'count_value',count_value,'count_sample_date',sample_date) from public.count_samples where pond_id='e8300000-0000-0000-0000-000000000002' and count_value=50;
set local role authenticated;
select pg_temp.assert_protocol((select estimated_biomass_kg=2000 and estimated_survival_percent=80 and calculated_at is not null from public.get_pond_operational_metrics('e8300000-0000-0000-0000-000000000002')),'Old count keeps dated values');

select set_config('request.jwt.claim.sub','e8100000-0000-0000-0000-000000000002',true);
do $$ begin
  begin
    perform * from public.get_pond_operational_metrics('e8300000-0000-0000-0000-000000000002');
    raise exception 'Foreign pond was readable';
  exception when insufficient_privilege then null;
  end;
end $$;
rollback;
