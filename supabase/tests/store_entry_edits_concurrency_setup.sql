\set ON_ERROR_STOP on
insert into auth.users(id,phone,raw_user_meta_data) values
 ('a1c10000-0000-0000-0000-000000000001','+919700008101','{"full_name":"Concurrent edit owner"}');
insert into public.farms(id,name,owner_user_id) values
 ('a1c20000-0000-0000-0000-000000000001','Concurrent edit farm','a1c10000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','a1c10000-0000-0000-0000-000000000001',false);
set role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','a1c30000-0000-0000-0000-000000000001',
 'farm_id','a1c20000-0000-0000-0000-000000000001','name','Concurrent edit pond','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('a1c30000-0000-0000-0000-000000000001','a1c40000-0000-0000-0000-000000000001',
 12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Concurrent hatchery','VANNAMEI',0);
select public.add_inventory_purchase('a1c50000-0000-0000-0000-000000000001','a1c20000-0000-0000-0000-000000000001',
 'Feed','CP','CP',2,2,'bags',25,'bags',1000) product \gset
select public.save_inventory_feed_record('a1c30000-0000-0000-0000-000000000001',current_date-20,null,
 array[0,0,0,0]::numeric[],10,'08:00','',:'product');
select public.add_inventory_purchase('a1c50000-0000-0000-0000-000000000002','a1c20000-0000-0000-0000-000000000001',
 'Other','Removal race',null,null,50,'kg',null,null,500);
select public.add_inventory_purchase('a1c50000-0000-0000-0000-000000000003','a1c20000-0000-0000-0000-000000000001',
 'Other','Revision race',null,null,50,'kg',null,null,500);
select public.save_store_pl_record('a1c80000-0000-0000-0000-000000000001','a1c20000-0000-0000-0000-000000000001',
 current_date,false,400,100,0.25,100,0);
