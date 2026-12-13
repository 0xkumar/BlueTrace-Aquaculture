\set ON_ERROR_STOP on
insert into auth.users(id,phone,raw_user_meta_data) values
 ('ca100000-0000-0000-0000-000000000001','+919700009681','{"full_name":"Unique owner"}'),
 ('ca100000-0000-0000-0000-000000000002','+919700009682','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('ca200000-0000-0000-0000-000000000001','Unique Store','ca100000-0000-0000-0000-000000000001','Asia/Kolkata'),
 ('ca200000-0000-0000-0000-000000000002','Other Store','ca100000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','ca100000-0000-0000-0000-000000000001',false);
set role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','ca300000-0000-0000-0000-000000000001',
 'farm_id','ca200000-0000-0000-0000-000000000001','name','Unique test pond','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('ca300000-0000-0000-0000-000000000001','ca400000-0000-0000-0000-000000000001',
 12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Test hatchery','VANNAMEI',0);
select public.add_store_purchase('ca500000-0000-0000-0000-000000000001','ca200000-0000-0000-0000-000000000001',
 'Probiotics','XYZ',null,null,10,'kg',0.5,'packets',100,null,current_date);
select pg_sleep(0.01);
select public.add_store_purchase('ca500000-0000-0000-0000-000000000002','ca200000-0000-0000-0000-000000000001',
 'Minerals','XYZ',null,null,5,'kg',1,'bottles',50,null,current_date);
select public.add_store_purchase('ca500000-0000-0000-0000-000000000003','ca200000-0000-0000-0000-000000000001',
 'Feed','Avanti','Avanti',1,2,'bags',25,'bags',1000,'1',current_date);
select public.add_store_purchase('ca500000-0000-0000-0000-000000000004','ca200000-0000-0000-0000-000000000001',
 'Feed','Avanthi','Avanthi',1,2,'bags',20,'bags',900,'1',current_date);
select public.save_inventory_feed_record('ca300000-0000-0000-0000-000000000001',current_date,null,
 array[0,0,0,0]::numeric[],1,'08:00','',
 (select product_id from public.inventory_receipts where id='ca500000-0000-0000-0000-000000000003'));
reset role;

create table public.unique_store_upgrade_snapshot as select jsonb_build_object(
 'receipts',(select jsonb_agg(to_jsonb(r) order by id) from public.inventory_receipts r),
 'allocations',(select jsonb_agg(to_jsonb(a) order by id) from public.inventory_allocations a),
 'usage',(select jsonb_agg(to_jsonb(u) order by id) from public.inventory_usage u),
 'feed_entries',(select jsonb_agg(to_jsonb(e) order by id) from public.pond_feed_entries e)) as value;
