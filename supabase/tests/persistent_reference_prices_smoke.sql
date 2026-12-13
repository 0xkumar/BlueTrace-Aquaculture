\set ON_ERROR_STOP on
begin;
set local timezone='Pacific/Honolulu';
create function pg_temp.assert_price(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
('f8100000-0000-4000-8000-000000000001','+919710008101','{"full_name":"Persistent price admin"}'),
('f8100000-0000-4000-8000-000000000002','+919710008102','{"full_name":"Persistent price farmer"}'),
('f8100000-0000-4000-8000-000000000003','+919710008103','{"full_name":"Persistent price technician"}'),
('f8100000-0000-4000-8000-000000000004','+919710008104','{"full_name":"Suspended price admin"}');
update public.profiles set user_type='ADMIN' where id in ('f8100000-0000-4000-8000-000000000001','f8100000-0000-4000-8000-000000000004');
update public.profiles set user_type='TECHNICIAN' where id='f8100000-0000-4000-8000-000000000003';
update public.profiles set status='SUSPENDED' where id='f8100000-0000-4000-8000-000000000004';
insert into public.reference_shrimp_prices(id,species,count_value,price_per_kg,market_location,price_date,created_by,created_at) values
('f8200000-0000-4000-8000-000000000001','VANNAMEI',40,400,'India',(now() at time zone 'Asia/Kolkata')::date-40,'f8100000-0000-4000-8000-000000000001',now()-interval '40 days'),
('f8200000-0000-4000-8000-000000000002','VANNAMEI',50,300,'India',(now() at time zone 'Asia/Kolkata')::date-40,'f8100000-0000-4000-8000-000000000001',now()-interval '40 days'),
('f8200000-0000-4000-8000-000000000003','VANNAMEI',50,350,'India',(now() at time zone 'Asia/Kolkata')::date-5,'f8100000-0000-4000-8000-000000000001',now()-interval '5 days'),
('f8200000-0000-4000-8000-000000000004','VANNAMEI',50,9999,'India',(now() at time zone 'Asia/Kolkata')::date+1,'f8100000-0000-4000-8000-000000000001',now()),
('f8200000-0000-4000-8000-000000000005','VANNAMEI',50,330,'Nellore',(now() at time zone 'Asia/Kolkata')::date-30,'f8100000-0000-4000-8000-000000000001',now()-interval '30 days'),
('f8200000-0000-4000-8000-000000000006','TIGER',50,600,'India',(now() at time zone 'Asia/Kolkata')::date-20,'f8100000-0000-4000-8000-000000000001',now()-interval '20 days'),
('f8200000-0000-4000-8000-000000000007','VANNAMEI',60,250,null,(now() at time zone 'Asia/Kolkata')::date-20,'f8100000-0000-4000-8000-000000000001',now()-interval '20 days'),
('f8200000-0000-4000-8000-000000000008','VANNAMEI',40,9999,'Legacy future only',(now() at time zone 'Asia/Kolkata')::date+1,'f8100000-0000-4000-8000-000000000001',now());
-- Simulate crossing India midnight by aging future records to today's date
-- without an explicit publication write. Their frozen eligibility stays false.
alter table public.reference_shrimp_prices disable trigger reference_price_list_tracking;
update public.reference_shrimp_prices set price_date=(now() at time zone 'Asia/Kolkata')::date
where id in ('f8200000-0000-4000-8000-000000000004','f8200000-0000-4000-8000-000000000008');
update public.reference_price_lists set price_date=(now() at time zone 'Asia/Kolkata')::date
where species='VANNAMEI' and market_key in ('India','Legacy future only')
  and price_date=(now() at time zone 'Asia/Kolkata')::date+1;
alter table public.reference_shrimp_prices enable trigger reference_price_list_tracking;

-- A real current crop and count make the financial RPC exercise the same list.
insert into public.farms(id,name,owner_user_id,timezone) values
('f8300000-0000-4000-8000-000000000001','Persistent prices farm','f8100000-0000-4000-8000-000000000002','Asia/Kolkata');
select set_config('request.jwt.claim.sub','f8100000-0000-4000-8000-000000000002',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
  'id','f8400000-0000-4000-8000-000000000001','farm_id','f8300000-0000-4000-8000-000000000001',
  'name','Persistent prices pond','species','VANNAMEI','check_tray_count',3,
  'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
),null,null);
reset role;
-- Direct fixtures do not require stocked PL from Store; normal crop selection,
-- access checks and snapshot selection still run in the financial read below.
update public.ponds set stocking_date=(now() at time zone 'Asia/Kolkata')::date-60,purchased_pl=100000,species='VANNAMEI'
where id='f8400000-0000-4000-8000-000000000001';
insert into public.pond_crop_cycles(pond_id,stocking_date,species) values
('f8400000-0000-4000-8000-000000000001',(now() at time zone 'Asia/Kolkata')::date-60,'VANNAMEI');
insert into public.count_samples(id,pond_id,sample_date,count_value,entered_by) values
('f8500000-0000-4000-8000-000000000001','f8400000-0000-4000-8000-000000000001',(now() at time zone 'Asia/Kolkata')::date,50,'f8100000-0000-4000-8000-000000000002');
-- Retain only the explicit fixture estimate for this exact count and crop.
delete from public.pond_metric_snapshots where pond_id='f8400000-0000-4000-8000-000000000001';
insert into public.pond_metric_snapshots(pond_id,calculated_at,latest_count_sample_id,estimated_biomass_kg,calculation_payload_json)
values('f8400000-0000-4000-8000-000000000001',clock_timestamp(),'f8500000-0000-4000-8000-000000000001',250,
 jsonb_build_object('count_value',50,'count_sample_date',(now() at time zone 'Asia/Kolkata')::date,
 'count_updated_at',(select updated_at from public.count_samples where id='f8500000-0000-4000-8000-000000000001'),
 'method','YESTERDAY_FEED','total_stocked_pl',100000));

select set_config('request.jwt.claim.sub','f8100000-0000-4000-8000-000000000001',true);
set local role authenticated;
do $$
declare original jsonb; saved jsonb; today date:=(now() at time zone 'Asia/Kolkata')::date;
begin
  perform pg_temp.assert_price((select count(*)=1 and min(price_per_kg)=350 and min(price_date)=today-5
    from public.current_reference_shrimp_prices where species='VANNAMEI' and market_location='India'),
    'Previous-day list persists; historical counts and aged unpublished future prices are excluded');
  perform pg_temp.assert_price(not exists(select 1 from public.current_reference_price_lists where market_key='Legacy future only'),
    'Reaching a future publication date does not make it eligible at midnight');
  begin
    perform public.save_current_reference_price_batch('VANNAMEI','Legacy future only','[]','[{"id":null,"count_value":40,"price_per_kg":-1}]');
    raise exception 'FAILED: invalid new current list was published';
  exception when invalid_parameter_value then null; end;
  perform pg_temp.assert_price((select price_per_kg=9999 from public.reference_shrimp_prices where id='f8200000-0000-4000-8000-000000000008')
    and (select not is_published from public.reference_price_lists where market_key='Legacy future only' and price_date=today),
    'Validation failure rolls back unpublished-row cleanup and publication markers');
  saved:=public.save_current_reference_price_batch('VANNAMEI','Legacy future only','[]','[{"id":null,"count_value":40,"price_per_kg":290}]');
  perform pg_temp.assert_price((select count(*)=1 and min(price_per_kg)=290 from public.current_reference_shrimp_prices where market_location='Legacy future only')
    and not exists(select 1 from public.reference_shrimp_prices where id='f8200000-0000-4000-8000-000000000008'),
    'An explicit current save replaces hidden previously-future rows without a false stale conflict');
  perform pg_temp.assert_price((select price_per_kg=330 from public.current_reference_shrimp_prices where id='f8200000-0000-4000-8000-000000000005'),
    'Each market keeps its own latest list');
  perform pg_temp.assert_price((select price_per_kg=600 from public.current_reference_shrimp_prices where id='f8200000-0000-4000-8000-000000000006'),
    'Each species keeps its own latest list');
  perform public.save_current_reference_price_batch('VANNAMEI','Legacy future only',saved,'[]');
  perform pg_temp.assert_price(public.get_live_pond_stock_value('f8400000-0000-4000-8000-000000000001')=87500,
    'Stock valuation reads current prior-day prices');
  select jsonb_agg(jsonb_build_object('id',id,'count_value',count_value,'price_per_kg',price_per_kg)) into original
  from public.current_reference_shrimp_prices where species='VANNAMEI' and market_location='India';
  saved:=public.save_current_reference_price_batch('VANNAMEI','India',original,
    '[{"id":"f8200000-0000-4000-8000-000000000003","count_value":50,"price_per_kg":400},{"id":null,"count_value":70,"price_per_kg":280}]');
  perform pg_temp.assert_price(jsonb_array_length(saved)=2,'One save publishes additions and edits together');
  perform pg_temp.assert_price((select price_per_kg=400 and price_date=today-5 and created_at=now()-interval '5 days'
    from public.reference_shrimp_prices where id='f8200000-0000-4000-8000-000000000003'),
    'Editing active list preserves ID, original date and creation metadata');
  perform pg_temp.assert_price(public.get_live_pond_stock_value('f8400000-0000-4000-8000-000000000001')=100000,
    'Stock valuation immediately agrees with the edited current rate');
  perform pg_temp.assert_price((select price_per_kg=9999 from public.reference_shrimp_prices where id='f8200000-0000-4000-8000-000000000004'),
    'Saving current prices cannot overwrite future records');
  begin
    perform public.save_current_reference_price_batch('VANNAMEI','India',original,original);
    raise exception 'FAILED: stale current editor overwrote a newer save';
  exception when serialization_failure then null; end;
  perform pg_temp.assert_price(public.save_current_reference_price_batch('VANNAMEI','India',saved,'[]')='[]','Admin can remove the entire active list');
  perform pg_temp.assert_price(not exists(select 1 from public.current_reference_shrimp_prices where species='VANNAMEI' and market_location='India'),
    'Empty active publication does not resurrect historical counts');
  perform pg_temp.assert_price(exists(select 1 from public.reference_price_lists where species='VANNAMEI' and market_key='India' and price_date=today-5),
    'Empty publication retains its list marker');
  perform pg_temp.assert_price(exists(select 1 from public.current_reference_price_lists where species='VANNAMEI' and market_key='India' and price_date=today-5),
    'Admin list view retains an empty market after a reload');
  -- Isolate the stock check from the other independently published markets.
  perform public.save_current_reference_price_batch('VANNAMEI','Nellore',
    '[{"id":"f8200000-0000-4000-8000-000000000005","count_value":50,"price_per_kg":330}]','[]');
  perform pg_temp.assert_price(public.get_live_pond_stock_value('f8400000-0000-4000-8000-000000000001') is null,
    'Stock valuation cannot recover a removed historical rate');
  perform pg_temp.assert_price(exists(select 1 from public.current_reference_price_lists where species='VANNAMEI' and market_key='Nellore'),
    'Empty non-India market remains selectable');
  saved:=public.save_current_reference_price_batch('VANNAMEI','India','[]','[{"id":null,"count_value":50,"price_per_kg":410}]');
  perform pg_temp.assert_price((select count(*)=1 and min(price_per_kg)=410 and min(price_date)=today-5
    from public.current_reference_shrimp_prices where species='VANNAMEI' and market_location='India'),
    'Saving after an empty list replaces it immediately without creating daily rows');
  perform pg_temp.assert_price(public.get_live_pond_stock_value('f8400000-0000-4000-8000-000000000001')=102500,
    'Stock valuation resumes with the new saved rate');
  saved:=public.save_current_reference_price_batch('VANNAMEI','Brand new market','[]','[{"id":null,"count_value":40,"price_per_kg":0}]');
  perform pg_temp.assert_price((select price_date=today and price_per_kg=0 from public.current_reference_shrimp_prices where id=(saved->0->>'id')::uuid),
    'First publication uses India today even when database timezone differs; zero is valid');
  perform public.save_reference_price_batch('VANNAMEI',today,'Legacy empty','[]','[]');
  perform pg_temp.assert_price(exists(select 1 from public.reference_price_lists where species='VANNAMEI' and market_key='Legacy empty' and price_date=today),
    'Legacy dated API also records intentionally empty publications');
  begin
    perform public.save_current_reference_price_batch('VANNAMEI','India',
      '[{"id":"f8200000-0000-4000-8000-000000000003","count_value":50,"price_per_kg":400}]','[{"id":null,"count_value":50,"price_per_kg":-1}]');
    raise exception 'FAILED: negative price saved';
  exception when invalid_parameter_value then null; end;
end $$;
reset role;
-- Legacy direct deletion also retains the selected empty list.
delete from public.reference_shrimp_prices where id='f8200000-0000-4000-8000-000000000007';
select pg_temp.assert_price(exists(select 1 from public.reference_price_lists where species='VANNAMEI' and market_key='' and price_date=(now() at time zone 'Asia/Kolkata')::date-20),
 'Legacy row deletion retains the normalized null-market marker');

select set_config('request.jwt.claim.sub','f8100000-0000-4000-8000-000000000002',true);
set local role authenticated;
select pg_temp.assert_price((select count(*)=1 and min(price_per_kg)=410 from public.current_reference_shrimp_prices where species='VANNAMEI' and market_location='India'),
 'Farmer sees current saved prices under the underlying row policies');
do $$ begin
  begin perform public.save_current_reference_price_batch('VANNAMEI','India','[]','[]'); raise exception 'FAILED: farmer published prices'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','f8100000-0000-4000-8000-000000000003',true);
select pg_temp.assert_price(not exists(select 1 from public.current_reference_shrimp_prices),'Technician cannot read shrimp prices through the current view');
do $$ begin
  begin perform public.save_current_reference_price_batch('VANNAMEI','India','[]','[]'); raise exception 'FAILED: technician published prices'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','f8100000-0000-4000-8000-000000000004',true);
do $$ begin
  begin perform public.save_current_reference_price_batch('VANNAMEI','India','[]','[]'); raise exception 'FAILED: suspended admin published prices'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role anon;
do $$ begin
  begin perform * from public.current_reference_shrimp_prices; raise exception 'FAILED: anonymous price read'; exception when insufficient_privilege then null; end;
  begin perform public.save_current_reference_price_batch('VANNAMEI','India','[]','[]'); raise exception 'FAILED: anonymous price write'; exception when insufficient_privilege then null; end;
end $$;
rollback;
