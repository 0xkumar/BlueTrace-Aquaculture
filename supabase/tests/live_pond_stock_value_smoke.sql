\set ON_ERROR_STOP on
begin;
create function pg_temp.assert_true(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
('da100000-0000-4000-8000-000000000001','+919710001001','{"full_name":"Value owner"}'),
('da100000-0000-4000-8000-000000000002','+919710001002','{"full_name":"Price admin"}'),
('da100000-0000-4000-8000-000000000003','+919710001003','{"full_name":"Foreign farmer"}'),
('da100000-0000-4000-8000-000000000004','+919710001004','{"full_name":"Staff without financial access"}');
update public.profiles set user_type='ADMIN' where id='da100000-0000-4000-8000-000000000002';
insert into public.farms(id,name,owner_user_id) values('da200000-0000-4000-8000-000000000001','Stock value farm','da100000-0000-4000-8000-000000000001');
insert into public.ponds(id,farm_id,name,species,stocking_date,purchased_pl,created_by,boundary_geojson) values
('da300000-0000-4000-8000-000000000001','da200000-0000-4000-8000-000000000001','Value Vannamei','VANNAMEI',(now() at time zone 'Asia/Kolkata')::date-60,100000,'da100000-0000-4000-8000-000000000001','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'),
('da300000-0000-4000-8000-000000000002','da200000-0000-4000-8000-000000000001','Value Tiger','TIGER',(now() at time zone 'Asia/Kolkata')::date-60,100000,'da100000-0000-4000-8000-000000000001','{"type":"Polygon","coordinates":[[[81.002,16],[81.003,16],[81.003,16.001],[81.002,16]]]}');
insert into public.feed_products(id,brand,product_name) values('da500000-0000-4000-8000-000000000001','Value fixture','Grower');
insert into public.count_samples(id,pond_id,sample_date,count_value,entered_by) values
('da600000-0000-4000-8000-000000000001','da300000-0000-4000-8000-000000000001',(now() at time zone 'Asia/Kolkata')::date,50,'da100000-0000-4000-8000-000000000001'),
('da600000-0000-4000-8000-000000000002','da300000-0000-4000-8000-000000000002',(now() at time zone 'Asia/Kolkata')::date,50,'da100000-0000-4000-8000-000000000001');
insert into public.pond_feed_entries(pond_id,feed_date,session_number,feed_product_id,quantity_kg,unit_price_snapshot,entered_by) values
('da300000-0000-4000-8000-000000000001',(now() at time zone 'Asia/Kolkata')::date,1,'da500000-0000-4000-8000-000000000001',6.875,100,'da100000-0000-4000-8000-000000000001'),
('da300000-0000-4000-8000-000000000002',(now() at time zone 'Asia/Kolkata')::date,1,'da500000-0000-4000-8000-000000000001',8,100,'da100000-0000-4000-8000-000000000001');
insert into public.farm_members(farm_id,user_id,role,can_view_financials) values('da200000-0000-4000-8000-000000000001','da100000-0000-4000-8000-000000000004','MANAGER',false);
select set_config('request.jwt.claim.sub','da100000-0000-4000-8000-000000000001',true);
set local role authenticated;
select pg_temp.assert_true((select estimated_biomass_kg=250 from public.get_pond_operational_metrics('da300000-0000-4000-8000-000000000001')),'Real feed/count inputs yield 250 kg biomass');
select pg_temp.assert_true((select estimated_stock_value is null from public.get_pond_cycle_financials('da300000-0000-4000-8000-000000000001')),'No matching published price is unavailable, not fake zero');
select pg_temp.assert_true((select feed_cost=687.5 from public.get_pond_cycle_financials('da300000-0000-4000-8000-000000000001')),'Existing expense totals are unchanged');
select set_config('request.jwt.claim.sub','da100000-0000-4000-8000-000000000002',true);
do $$
declare
  today date:=(now() at time zone 'Asia/Kolkata')::date;
  saved jsonb;
  snapshots_before integer;
begin
  select count(*) into snapshots_before from public.pond_metric_snapshots where pond_id='da300000-0000-4000-8000-000000000001';
  saved=public.save_reference_price_batch('VANNAMEI',today,'India','[]','[{"id":null,"count_value":50,"price_per_kg":320}]');
  perform pg_temp.assert_true((select estimated_stock_value=80000 from public.get_pond_cycle_financials('da300000-0000-4000-8000-000000000001')),'Published admin prices immediately produce biomass times price');
  perform pg_temp.assert_true((select estimated_stock_value=80000 from public.get_pond_financials('da300000-0000-4000-8000-000000000001')),'Legacy financial reader uses the same live value');
  saved=public.save_reference_price_batch('VANNAMEI',today,'India',saved,jsonb_build_array(jsonb_build_object('id',saved->0->>'id','count_value',50,'price_per_kg',400)));
  perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001')=100000,'Editing price changes the value without another feed/count entry');
  perform pg_temp.assert_true((select count(*)=snapshots_before from public.pond_metric_snapshots where pond_id='da300000-0000-4000-8000-000000000001'),'Price saves do not rewrite biological snapshots');
  perform public.save_reference_price_batch('VANNAMEI',today+1,'India','[]','[{"id":null,"count_value":50,"price_per_kg":9999}]');
  perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001')=100000,'Future prices are excluded');
  perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000002') is null,'Tiger cannot borrow Vannamei prices');
  perform public.save_reference_price_batch('TIGER',today,'India','[]','[{"id":null,"count_value":50,"price_per_kg":600}]');
  perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000002')=150000,'Tiger uses its own species price');
  perform public.save_reference_price_batch('VANNAMEI',today,'India',saved,'[]');
  perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001') is null,'Deleting the applicable price removes the estimate');
  saved=public.save_reference_price_batch('VANNAMEI',today-1,'India','[]','[{"id":null,"count_value":50,"price_per_kg":300}]');
  perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001')=75000,'Latest published prior-day price remains usable');
end $$;
reset role;
-- Isolate pricing-band tests from changes to biological feed percentages.
insert into public.reference_shrimp_prices(species,count_value,price_per_kg,price_date,market_location,created_by) values
('VANNAMEI',60,360,(now() at time zone 'Asia/Kolkata')::date,'India','da100000-0000-4000-8000-000000000002'),
('VANNAMEI',70,275,(now() at time zone 'Asia/Kolkata')::date,'India','da100000-0000-4000-8000-000000000002'),
('VANNAMEI',100,280,(now() at time zone 'Asia/Kolkata')::date,'India','da100000-0000-4000-8000-000000000002'),
('VANNAMEI',200,155,(now() at time zone 'Asia/Kolkata')::date,'India','da100000-0000-4000-8000-000000000002');
do $$
declare band record; snapshot uuid;
begin
  for band in select * from (values (50::numeric,75000::numeric),(55,90000),(60,90000),(61,88750),(62,87500),(63,86250),(63.01,68750),(64,68750),(69.99,68750),(70,68750),(100,70000),(101,69750),(110,67500),(120,65000),(159.5,55125),(159.99,55002.5),(160,38750),(170,38750),(201,38750)) t(count_value,value) loop
    update public.count_samples set count_value=band.count_value where id='da600000-0000-4000-8000-000000000001';
    select id into snapshot from public.pond_metric_snapshots where pond_id='da300000-0000-4000-8000-000000000001' order by calculated_at desc limit 1;
    update public.pond_metric_snapshots set estimated_biomass_kg=250 where id=snapshot;
    perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001') is not distinct from band.value,'Count bands match existing PondEconomics pricing');
  end loop;
  insert into public.reference_shrimp_prices(species,count_value,price_per_kg,price_date,market_location,created_by) values
  ('VANNAMEI',40,400,(now() at time zone 'Asia/Kolkata')::date,'India','da100000-0000-4000-8000-000000000002'),
  ('VANNAMEI',50,350,(now() at time zone 'Asia/Kolkata')::date,'India','da100000-0000-4000-8000-000000000002'),
  ('VANNAMEI',90,280,(now() at time zone 'Asia/Kolkata')::date,'India','da100000-0000-4000-8000-000000000002');
  update public.reference_shrimp_prices set price_per_kg=270 where species='VANNAMEI' and count_value=100;
  for band in select * from (values (40::numeric,100000::numeric),(41,98750),(42,97500),(43,96250),(43.01,87500),(44,87500),(49,87500),(50,87500),(90,70000),(91,68750),(91.99,67512.5),(92,67500),(93,67500),(99,67500),(100,67500)) t(count_value,value) loop
    update public.count_samples set count_value=band.count_value where id='da600000-0000-4000-8000-000000000001';
    select id into snapshot from public.pond_metric_snapshots where pond_id='da300000-0000-4000-8000-000000000001' order by calculated_at desc limit 1;
    update public.pond_metric_snapshots set estimated_biomass_kg=250 where id=snapshot;
    perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001')=band.value,'Confirmed five-rupee pricing examples and three-count cutoff');
  end loop;
  update public.count_samples set count_value=50,sample_date=(now() at time zone 'Asia/Kolkata')::date-9 where id='da600000-0000-4000-8000-000000000001';
  select id into snapshot from public.pond_metric_snapshots where pond_id='da300000-0000-4000-8000-000000000001' order by calculated_at desc limit 1;
  update public.pond_metric_snapshots set estimated_biomass_kg=250 where id=snapshot;
  perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001') is null,'Stale count cannot value a running crop');
  update public.count_samples set sample_date=(now() at time zone 'Asia/Kolkata')::date where id='da600000-0000-4000-8000-000000000001';
  select id into snapshot from public.pond_metric_snapshots where pond_id='da300000-0000-4000-8000-000000000001' order by calculated_at desc limit 1;
  update public.pond_metric_snapshots set estimated_biomass_kg=null where id=snapshot;
  perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001') is null,'Latest unavailable biomass does not reuse an older estimate');
  update public.pond_metric_snapshots set estimated_biomass_kg=250,calculated_at=now()-interval '70 days' where id=snapshot;
  -- All snapshots now predate a newly started crop; old count data is excluded.
  update public.pond_crop_cycles set closed_at=now()-interval '1 day' where pond_id='da300000-0000-4000-8000-000000000001';
  update public.ponds set stocking_date=(now() at time zone 'Asia/Kolkata')::date where id='da300000-0000-4000-8000-000000000001';
  insert into public.pond_crop_cycles(pond_id,stocking_date,species) values('da300000-0000-4000-8000-000000000001',(now() at time zone 'Asia/Kolkata')::date,'VANNAMEI');
  update public.pond_metric_snapshots set calculated_at=now()-interval '1 day' where pond_id='da300000-0000-4000-8000-000000000001';
  perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001') is null,'Previous-crop biomass is not reused after restocking');
  update public.ponds set status='FULLY_HARVESTED' where id='da300000-0000-4000-8000-000000000001';
  perform pg_temp.assert_true(public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001')=0,'Fully harvested ponds have no remaining stock value');
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','da100000-0000-4000-8000-000000000003',true);
do $$ begin
  begin perform public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001'); raise exception 'FAILED: Foreign owner saw value'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','da100000-0000-4000-8000-000000000004',true);
do $$ begin
  begin perform public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001'); raise exception 'FAILED: Staff without financial permission saw value'; exception when insufficient_privilege then null; end;
end $$;
reset role;
set local role anon;
do $$ begin
  begin perform public.get_live_pond_stock_value('da300000-0000-4000-8000-000000000001'); raise exception 'FAILED: Anonymous caller saw value'; exception when insufficient_privilege then null; end;
end $$;
rollback;
