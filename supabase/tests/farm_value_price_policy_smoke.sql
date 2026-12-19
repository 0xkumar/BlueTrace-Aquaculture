\set ON_ERROR_STOP on
begin;
set local timezone='Pacific/Honolulu';
create function pg_temp.assert_farm_price(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;

insert into auth.users(id,phone,raw_user_meta_data) values
('fa100000-0000-4000-8000-000000000001','+919710001501','{"full_name":"Farm value owner"}'),
('fa100000-0000-4000-8000-000000000002','+919710001502','{"full_name":"Farm price admin"}'),
('fa100000-0000-4000-8000-000000000003','+919710001503','{"full_name":"Other farm owner"}'),
('fa100000-0000-4000-8000-000000000004','+919710001504','{"full_name":"Staff without financial access"}');
update public.profiles set user_type='ADMIN' where id='fa100000-0000-4000-8000-000000000002';
insert into public.farms(id,name,owner_user_id,timezone) values
('fa200000-0000-4000-8000-000000000001','Running farm price policy','fa100000-0000-4000-8000-000000000001','Asia/Kolkata');
insert into public.farm_members(farm_id,user_id,role,can_view_financials) values
('fa200000-0000-4000-8000-000000000001','fa100000-0000-4000-8000-000000000004','MANAGER',false);
select set_config('request.jwt.claim.sub','fa100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
  'id','fa300000-0000-4000-8000-000000000001','farm_id','fa200000-0000-4000-8000-000000000001',
  'name','India value pond','species','VANNAMEI','check_tray_count',3,
  'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
),null,null);
reset role;
update public.ponds set stocking_date=(now() at time zone 'Asia/Kolkata')::date-60,
  purchased_pl=100000,species='VANNAMEI' where id='fa300000-0000-4000-8000-000000000001';
insert into public.pond_crop_cycles(id,pond_id,stocking_date,species) values
('fa400000-0000-4000-8000-000000000001','fa300000-0000-4000-8000-000000000001',
 (now() at time zone 'Asia/Kolkata')::date-60,'VANNAMEI');
insert into public.count_samples(id,pond_id,sample_date,count_value,entered_by) values
('fa500000-0000-4000-8000-000000000001','fa300000-0000-4000-8000-000000000001',
 (now() at time zone 'Asia/Kolkata')::date,50,'fa100000-0000-4000-8000-000000000001');

-- Recreate a valid estimate after each input edit, independently of feed rules.
create function pg_temp.farm_price_estimate(p_count numeric) returns void language plpgsql as $$
declare stock record; doc integer;
begin
  update public.count_samples set count_value=p_count
  where id='fa500000-0000-4000-8000-000000000001';
  delete from public.pond_metric_snapshots where pond_id='fa300000-0000-4000-8000-000000000001';
  select * into stock from public.pond_insights_stock('fa300000-0000-4000-8000-000000000001',
    (now() at time zone 'Asia/Kolkata')::date);
  select (now() at time zone 'Asia/Kolkata')::date-coalesce(culture_origin_date,stocking_date)
    into doc from public.ponds where id='fa300000-0000-4000-8000-000000000001';
  insert into public.pond_metric_snapshots(pond_id,calculated_at,latest_count_sample_id,estimated_biomass_kg,calculation_payload_json)
  values('fa300000-0000-4000-8000-000000000001',clock_timestamp(),'fa500000-0000-4000-8000-000000000001',250,
   jsonb_build_object('count_value',p_count,'count_sample_date',(now() at time zone 'Asia/Kolkata')::date,
    'count_updated_at',(select updated_at from public.count_samples where id='fa500000-0000-4000-8000-000000000001'),
    'method',case when doc<=25 then 'DENSITY_DOC' else 'YESTERDAY_FEED' end,
    'doc',doc,'crop_id',stock.crop_id,'stock_signature',stock.stock_signature,
    'available_pl',stock.available_pl,'total_stocked_pl',100000));
end $$;

insert into public.reference_shrimp_prices(species,count_value,price_per_kg,market_location,price_date,created_by)
select 'VANNAMEI',rates.count_value,rates.price,'India',(now() at time zone 'Asia/Kolkata')::date-20,
 'fa100000-0000-4000-8000-000000000002'::uuid
from (values (40,400),(50,350),(100,280),(120,277),(160,199),(170,188),(200,150),(250,999)) rates(count_value,price);
insert into public.reference_shrimp_prices(species,count_value,price_per_kg,market_location,price_date,created_by) values
('VANNAMEI',60,999,'India',(now() at time zone 'Asia/Kolkata')::date-40,'fa100000-0000-4000-8000-000000000002'),
('VANNAMEI',50,9999,'India',(now() at time zone 'Asia/Kolkata')::date+1,'fa100000-0000-4000-8000-000000000002'),
('VANNAMEI',40,9999,'Nellore',(now() at time zone 'Asia/Kolkata')::date,'fa100000-0000-4000-8000-000000000002'),
('VANNAMEI',41,9999,'Nellore',(now() at time zone 'Asia/Kolkata')::date,'fa100000-0000-4000-8000-000000000002'),
('VANNAMEI',50,9999,'Nellore',(now() at time zone 'Asia/Kolkata')::date,'fa100000-0000-4000-8000-000000000002'),
('VANNAMEI',100,9999,'Nellore',(now() at time zone 'Asia/Kolkata')::date,'fa100000-0000-4000-8000-000000000002'),
('VANNAMEI',200,9999,'Nellore',(now() at time zone 'Asia/Kolkata')::date,'fa100000-0000-4000-8000-000000000002'),
('TIGER',50,9999,'India',(now() at time zone 'Asia/Kolkata')::date,'fa100000-0000-4000-8000-000000000002');

select set_config('request.jwt.claim.sub','fa100000-0000-4000-8000-000000000002',true);
do $$
declare band record; snapshots_before integer;
begin
  for band in select * from (values
    (40::numeric,100000::numeric),(41,98750),(42,97500),(43,96250),(43.01,87500),(50,87500),
    (60,70000),(100,70000),(101,69750),(120,69250),(159.99,55002.5),
    (160,49750),(160.01,37500),(170,47000),(199.99,37500),(200,37500),
    (200.01,null),(201,null),(220,null),(250,null),(300,null)) t(count_value,value) loop
    perform pg_temp.farm_price_estimate(band.count_value);
    perform pg_temp.assert_farm_price(
      public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001') is not distinct from band.value,
      format('India-only exact/fallback/cutoff policy at count %s',band.count_value));
    perform pg_temp.assert_farm_price((select estimated_stock_value is not distinct from band.value
      and valuation_count=band.count_value
      and valuation_price_per_kg is not distinct from band.value/250
      from public.get_pond_insight_financials('fa300000-0000-4000-8000-000000000001')),
      format('Insights exposes the exact count and selected price at count %s',band.count_value));
  end loop;
  perform pg_temp.farm_price_estimate(50);
  select count(*) into snapshots_before from public.pond_metric_snapshots where pond_id='fa300000-0000-4000-8000-000000000001';
  update public.reference_shrimp_prices set price_per_kg=410
    where species='VANNAMEI' and market_location='India' and count_value=50
      and price_date=(now() at time zone 'Asia/Kolkata')::date-20;
  perform pg_temp.assert_farm_price(public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001')=102500,
    'An Admin edit changes live value immediately without a new count or feed record');
  perform pg_temp.assert_farm_price((select count(*)=snapshots_before from public.pond_metric_snapshots
    where pond_id='fa300000-0000-4000-8000-000000000001'),'Admin price edits preserve biological snapshots');
  update public.reference_shrimp_prices set price_per_kg=0
    where species='VANNAMEI' and market_location='India' and count_value=120;
  perform pg_temp.farm_price_estimate(120);
  perform pg_temp.assert_farm_price(public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001')=0,
    'An explicitly saved zero exact rate is valid');
  delete from public.reference_shrimp_prices where species='VANNAMEI' and market_location='India'
    and count_value=100 and price_date=(now() at time zone 'Asia/Kolkata')::date-20;
  perform pg_temp.farm_price_estimate(140);
  perform pg_temp.assert_farm_price(public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001') is null,
    'A missing India 100-count anchor cannot borrow another market rate');
  delete from public.reference_shrimp_prices where species='VANNAMEI' and market_location='India'
    and count_value=40;
  perform pg_temp.farm_price_estimate(41);
  perform pg_temp.assert_farm_price(public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001') is null,
    'A missing India lower bound cannot borrow another market bound or exact rate');
end $$;

-- The old count has today's date, which passes a date-only crop check after
-- restart. Its permanent link must still exclude it from the new cycle.
update public.pond_crop_cycles set closed_at=clock_timestamp()
  where id='fa400000-0000-4000-8000-000000000001';
update public.ponds set stocking_date=(now() at time zone 'Asia/Kolkata')::date
  where id='fa300000-0000-4000-8000-000000000001';
insert into public.pond_crop_cycles(id,pond_id,stocking_date,species) values
('fa400000-0000-4000-8000-000000000002','fa300000-0000-4000-8000-000000000001',
 (now() at time zone 'Asia/Kolkata')::date,'VANNAMEI');
select pg_temp.farm_price_estimate(50);
select pg_temp.assert_farm_price(public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001') is null,
 'Previous-cycle count is excluded even when its sample date is the new stocking date');
-- Verify successful valuation once the count is explicitly associated with the
-- new crop; normal record creation makes this ledger assignment automatically.
update public.pond_cycle_record_links set crop_id='fa400000-0000-4000-8000-000000000002'
  where source_table='count_samples' and record_id='fa500000-0000-4000-8000-000000000001';
select pg_temp.assert_farm_price(public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001')=102500,
 'Current-cycle count resumes valuation');

select set_config('request.jwt.claim.sub','fa100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select pg_temp.assert_farm_price(public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001')=102500,
 'Farmer can read their current financial estimate');
select set_config('request.jwt.claim.sub','fa100000-0000-4000-8000-000000000003',true);
do $$ begin
  begin perform public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001'); raise exception 'FAILED: Foreign owner saw value'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','fa100000-0000-4000-8000-000000000004',true);
do $$ begin
  begin perform public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001'); raise exception 'FAILED: Staff without financial permission saw value'; exception when insufficient_privilege then null; end;
end $$;
reset role;
update public.ponds set status='FULLY_HARVESTED' where id='fa300000-0000-4000-8000-000000000001';
select set_config('request.jwt.claim.sub','fa100000-0000-4000-8000-000000000002',true);
select pg_temp.assert_farm_price(public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001')=0,
 'A fully harvested pond has no remaining stock value');
set local role anon;
do $$ begin
  begin perform public.get_live_pond_stock_value('fa300000-0000-4000-8000-000000000001'); raise exception 'FAILED: Anonymous caller saw value'; exception when insufficient_privilege then null; end;
end $$;
rollback;
