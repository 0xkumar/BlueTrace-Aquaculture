\set ON_ERROR_STOP on
begin;
create function pg_temp.check_delete(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('f1e10000-0000-0000-0000-000000000001','+919700009621','{"full_name":"Delete owner"}'),
 ('f1e10000-0000-0000-0000-000000000002','+919700009622','{"full_name":"Delete manager","user_type":"MANAGER"}'),
 ('f1e10000-0000-0000-0000-000000000003','+919700009623','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('f1e20000-0000-0000-0000-000000000001','Deletion Store','f1e10000-0000-0000-0000-000000000001','Asia/Kolkata'),
 ('f1e20000-0000-0000-0000-000000000002','Foreign Store','f1e10000-0000-0000-0000-000000000003','Asia/Kolkata');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('f1e20000-0000-0000-0000-000000000001','f1e10000-0000-0000-0000-000000000002','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','f1e10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','f1e30000-0000-0000-0000-000000000001',
 'farm_id','f1e20000-0000-0000-0000-000000000001','name','Edit pond','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('f1e30000-0000-0000-0000-000000000001','f1e40000-0000-0000-0000-000000000001',
 12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Edit hatchery','VANNAMEI',0);

select public.add_inventory_purchase('f1e50000-0000-0000-0000-000000000001','f1e20000-0000-0000-0000-000000000001',
 'Feed','CP','CP',2,10,'kg',25,'bags',1000) product \gset
select public.save_inventory_feed_record('f1e30000-0000-0000-0000-000000000001',current_date-1,null,
 array[0,0,0,0]::numeric[],1,'08:00','',:'product');
select public.save_store_pl_record('f1e50000-0000-0000-0000-000000000002','f1e20000-0000-0000-0000-000000000001',current_date,false,1000,100,0.3,300,50);
select public.remove_store_pl_record('f1e50000-0000-0000-0000-000000000003','f1e20000-0000-0000-0000-000000000001',current_date,110,0.3,33);
select public.save_store_pl_record('f1e50000-0000-0000-0000-000000000004','f1e20000-0000-0000-0000-000000000001',current_date,false,500,0,0.4,200,0);
commit;
