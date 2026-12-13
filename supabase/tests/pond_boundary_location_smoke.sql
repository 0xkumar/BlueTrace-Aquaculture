\set ON_ERROR_STOP on
begin;
create function pg_temp.check_boundary(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('bf100000-0000-0000-0000-000000000001','+919811119601','{"full_name":"Pin owner"}'),
 ('bf100000-0000-0000-0000-000000000002','+919811119602','{"full_name":"Pin stranger"}');
insert into public.farms(id,name,owner_user_id) values
 ('bf200000-0000-0000-0000-000000000001','Pin farm','bf100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','bf100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_boundary_location(jsonb_build_object(
 'id','bf300000-0000-0000-0000-000000000001','farm_id','bf200000-0000-0000-0000-000000000001',
 'name','Mapped pond','species','VANNAMEI','area',2,'area_unit','acre','depth',5,'depth_unit','feet',
 'map_boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select pg_temp.check_boundary((select map_boundary_geojson is not null and map_boundary_updated_at is not null
 and pin_latitude between 16 and 16.001 and pin_longitude between 81 and 81.001 and pin_updated_at is not null
 and area=2 and area_square_meters=8093.7128448 and depth=5 and depth_meters=1.524 and boundary_geojson is null
 from public.ponds where id='bf300000-0000-0000-0000-000000000001'),'Boundary and centroid saved without changing measurements');
create temporary table boundary_before as select map_boundary_geojson,map_boundary_updated_at from public.ponds where id='bf300000-0000-0000-0000-000000000001';
select public.edit_pond_details('bf300000-0000-0000-0000-000000000001','Renamed pond',3,'acre',6,'feet');
select pg_temp.check_boundary((select p.map_boundary_geojson=b.map_boundary_geojson and p.map_boundary_updated_at=b.map_boundary_updated_at
 and area=3 and depth=6 from public.ponds p cross join boundary_before b where p.id='bf300000-0000-0000-0000-000000000001'),
 'Ordinary edits and size changes preserve the outline and its timestamp');
select public.edit_pond_details_with_boundary_location('bf300000-0000-0000-0000-000000000001','Replaced boundary',3,'acre',6,'feet',null,
 '{"type":"Polygon","coordinates":[[[82,17],[82.001,17],[82.001,17.001],[82,17]]]}'::jsonb);
select pg_temp.check_boundary((select pin_latitude between 17 and 17.001 and pin_longitude between 82 and 82.001
 and area=3 and area_square_meters=12140.5692672 from public.ponds where id='bf300000-0000-0000-0000-000000000001'),
 'Replacing the boundary updates the centroid without changing size');
do $$ begin
 begin
  perform public.edit_pond_details_with_boundary_location('bf300000-0000-0000-0000-000000000001','Must roll back',3,'acre',6,'feet',null,
   '{"type":"Polygon","coordinates":[[[81,16],[81.001,16.001],[81,16.001],[81.001,16],[81,16]]]}'::jsonb);
  raise exception 'FAILED: crossing boundary accepted';
 exception when sqlstate '22023' then null; end;
 begin
  update public.ponds set map_boundary_geojson=null where id='bf300000-0000-0000-0000-000000000001';
  raise exception 'FAILED: saved boundary removed';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.create_pond_with_boundary_location(jsonb_build_object('id','bf300000-0000-0000-0000-000000000099',
   'farm_id','bf200000-0000-0000-0000-000000000001','name','Invalid boundary','species','VANNAMEI',
   'area',1,'area_unit','acre','depth',5,'depth_unit','feet','map_boundary_geojson',
   '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81,16]]]}'::jsonb),null,null);
  raise exception 'FAILED: incomplete boundary accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.create_pond_with_boundary_location(jsonb_build_object('id','bf300000-0000-0000-0000-000000000098',
   'farm_id','bf200000-0000-0000-0000-000000000001','name','Missing boundary','species','VANNAMEI',
   'area',1,'area_unit','acre','depth',5,'depth_unit','feet'),null,null);
  raise exception 'FAILED: missing boundary accepted';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.check_boundary((select name='Replaced boundary' and pin_latitude between 17 and 17.001 from public.ponds
 where id='bf300000-0000-0000-0000-000000000001'),'Failed edit rolls back all details');
select pg_temp.check_boundary(not exists(select 1 from public.ponds where id in ('bf300000-0000-0000-0000-000000000099','bf300000-0000-0000-0000-000000000098')),
 'Failed creation leaves no partial pond');
-- Size corrections on historical mapped ponds retain the old footprint as location data.
select public.create_pond_with_initial_costs(jsonb_build_object('id','bf300000-0000-0000-0000-000000000002',
 'farm_id','bf200000-0000-0000-0000-000000000001','name','Legacy boundary pond','species','VANNAMEI',
 'depth',5,'depth_unit','feet','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.edit_pond_details('bf300000-0000-0000-0000-000000000002','Corrected legacy size',2,'acre',5,'feet');
select pg_temp.check_boundary((select boundary_geojson is null and map_boundary_geojson is not null
 and area=2 and area_square_meters=8093.7128448 from public.ponds where id='bf300000-0000-0000-0000-000000000002'),
 'Historical footprint survives manual size correction');
select set_config('request.jwt.claim.sub','bf100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.edit_pond_details_with_boundary_location('bf300000-0000-0000-0000-000000000001','Intruder',3,'acre',6,'feet',null,
   '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb);
  raise exception 'FAILED: another farmer edited the boundary';
 exception when insufficient_privilege then null; end;
end $$;
select pg_temp.check_boundary(not exists(select 1 from public.ponds where id='bf300000-0000-0000-0000-000000000001'),'Other farmers cannot read the boundary');
select set_config('request.jwt.claim.sub','bf100000-0000-0000-0000-000000000001',true);
select public.reset_farm_data_completely('bf400000-0000-0000-0000-000000000001','bf200000-0000-0000-0000-000000000001','Pin farm');
select pg_temp.check_boundary(not exists(select 1 from public.ponds where map_boundary_geojson is not null),'Farm reset clears boundaries with pond setup');
rollback;
