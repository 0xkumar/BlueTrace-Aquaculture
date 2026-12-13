\set ON_ERROR_STOP on
set time zone 'Asia/Kolkata';
insert into auth.users(id,phone,raw_user_meta_data) values
 ('f2100000-0000-0000-0000-000000000001','+919700008905','{"full_name":"Concurrent harvest owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('f2200000-0000-0000-0000-000000000001','Concurrent harvest farm','f2100000-0000-0000-0000-000000000001','Asia/Kolkata');
select set_config('request.jwt.claim.sub','f2100000-0000-0000-0000-000000000001',false);
set role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','f2300000-0000-0000-0000-000000000001',
 'farm_id','f2200000-0000-0000-0000-000000000001','name','Concurrent harvest pond','species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('f2300000-0000-0000-0000-000000000001','f2400000-0000-0000-0000-000000000001',125000,current_date-87,date_trunc('month',current_date)::date,3,'Hatchery','VANNAMEI',0);
