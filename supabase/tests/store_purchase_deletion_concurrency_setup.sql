\set ON_ERROR_STOP on
begin;
create function pg_temp.check_delete(value boolean,label text) returns void language plpgsql as $$
begin if value is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('e1e10000-0000-0000-0000-000000000001','+919700009611','{"full_name":"Delete owner"}'),
 ('e1e10000-0000-0000-0000-000000000002','+919700009612','{"full_name":"Delete manager","user_type":"MANAGER"}'),
 ('e1e10000-0000-0000-0000-000000000003','+919700009613','{"full_name":"Other owner"}');
insert into public.farms(id,name,owner_user_id,timezone) values
 ('e1e20000-0000-0000-0000-000000000001','Deletion Store','e1e10000-0000-0000-0000-000000000001','Asia/Kolkata'),
 ('e1e20000-0000-0000-0000-000000000002','Foreign Store','e1e10000-0000-0000-0000-000000000003','Asia/Kolkata');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('e1e20000-0000-0000-0000-000000000001','e1e10000-0000-0000-0000-000000000002','MANAGER','WRITE');
select set_config('request.jwt.claim.sub','e1e10000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object('id','e1e30000-0000-0000-0000-000000000001',
 'farm_id','e1e20000-0000-0000-0000-000000000001','name','Edit pond','species','VANNAMEI',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_cycle('e1e30000-0000-0000-0000-000000000001','e1e40000-0000-0000-0000-000000000001',
 12000,current_date-30,date_trunc('month',current_date-30)::date,3,'Edit hatchery','VANNAMEI',0);

select public.add_inventory_purchase('e1e50000-0000-0000-0000-000000000001','e1e20000-0000-0000-0000-000000000001',
 'Feed','CP','CP',2,10,'kg',25,'bags',1000);
select public.add_inventory_purchase('e1e50000-0000-0000-0000-000000000002','e1e20000-0000-0000-0000-000000000001',
 'Feed','CP','CP',3,10,'kg',25,'bags',1000);
commit;
