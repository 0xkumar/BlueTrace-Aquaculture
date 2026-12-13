\set ON_ERROR_STOP on
insert into auth.users(id,phone,raw_user_meta_data) values ('d1000000-0000-0000-0000-000000000099','+919700000099','{"full_name":"Concurrent Store owner"}');
insert into public.farms(id,name,owner_user_id) values('d2000000-0000-0000-0000-000000000099','Concurrent Store farm','d1000000-0000-0000-0000-000000000099');
select set_config('request.jwt.claim.sub','d1000000-0000-0000-0000-000000000099',false);
set role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','d3000000-0000-0000-0000-000000000099','farm_id','d2000000-0000-0000-0000-000000000099','name','Concurrent Store pond','species','VANNAMEI','boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('d3000000-0000-0000-0000-000000000099','d4000000-0000-0000-0000-000000000099',12000,current_date-10,date_trunc('month',current_date-10)::date,3,'Test','VANNAMEI');
select public.add_inventory_purchase('d5000000-0000-0000-0000-000000000099','d2000000-0000-0000-0000-000000000099','Feed','Concurrency','Concurrency',1,50,'kg',25,'bags',2400);
