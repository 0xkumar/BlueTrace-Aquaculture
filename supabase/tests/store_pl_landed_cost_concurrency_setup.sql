\set ON_ERROR_STOP on
insert into public.farms(id,name,owner_user_id) values
 ('ae200000-0000-0000-0000-000000000003','Concurrent PL cost farm','ae100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','ae100000-0000-0000-0000-000000000001',false);
set role authenticated;
select public.create_pond_with_initial_costs(jsonb_build_object(
 'id','ae300000-0000-0000-0000-000000000001',
 'farm_id','ae200000-0000-0000-0000-000000000003','name','Concurrent PL Cost Pond',
 'species','VANNAMEI','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.save_store_pl_record('ae500000-0000-0000-0000-000000000010',
 'ae200000-0000-0000-0000-000000000003',current_date,false,800,200,1,800,200);
