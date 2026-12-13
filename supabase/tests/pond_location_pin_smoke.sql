\set ON_ERROR_STOP on
begin;
create function pg_temp.check_pin(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %',label; end if; end $$;
insert into auth.users(id,phone,raw_user_meta_data) values
 ('bf100000-0000-0000-0000-000000000001','+919811119601','{"full_name":"Pin owner"}'),
 ('bf100000-0000-0000-0000-000000000002','+919811119602','{"full_name":"Pin stranger"}');
insert into public.farms(id,name,owner_user_id) values
 ('bf200000-0000-0000-0000-000000000001','Pin farm','bf100000-0000-0000-0000-000000000001');
select set_config('request.jwt.claim.sub','bf100000-0000-0000-0000-000000000001',true);
set local role authenticated;
select public.create_pond_with_location(jsonb_build_object(
 'id','bf300000-0000-0000-0000-000000000001','farm_id','bf200000-0000-0000-0000-000000000001',
 'name','Located pond','species','VANNAMEI','area',2,'area_unit','acre','depth',5,'depth_unit','feet',
 'pin_latitude',16.512,'pin_longitude',81.471),null,null);
select pg_temp.check_pin((select pin_latitude=16.512 and pin_longitude=81.471 and pin_updated_at is not null
 and area=2 and area_square_meters=8093.7128448 and depth=5 and depth_meters=1.524
 and boundary_geojson is null from public.ponds where id='bf300000-0000-0000-0000-000000000001'),
 'Creating a pin preserves manually entered measurements');
select public.edit_pond_details_with_location('bf300000-0000-0000-0000-000000000001','Relocated pond',2,'acre',5,'feet',null,16.513,81.472);
select pg_temp.check_pin((select pin_latitude=16.513 and pin_longitude=81.472 and area_square_meters=8093.7128448
 and boundary_geojson is null from public.ponds where id='bf300000-0000-0000-0000-000000000001'),
 'Editing the pin does not change area');
select public.edit_pond_details('bf300000-0000-0000-0000-000000000001','Renamed pond',2,'acre',6,'feet');
select pg_temp.check_pin((select pin_latitude=16.513 and pin_longitude=81.472 and depth=6
 from public.ponds where id='bf300000-0000-0000-0000-000000000001'),
 'Older clients and ordinary pond edits preserve the pin');
do $$ begin
 begin
  perform public.edit_pond_details_with_location('bf300000-0000-0000-0000-000000000001','Must not save',2,'acre',5,'feet',null,91,81);
  raise exception 'FAILED: invalid latitude accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.create_pond_with_location(jsonb_build_object('id','bf300000-0000-0000-0000-000000000099',
   'farm_id','bf200000-0000-0000-0000-000000000001','name','Invalid pin','species','VANNAMEI',
   'area',1,'area_unit','acre','depth',5,'depth_unit','feet','pin_latitude',16),null,null);
  raise exception 'FAILED: incomplete pin accepted';
 exception when sqlstate '22023' then null; end;
 begin
  update public.ponds set pin_latitude='NaN'::double precision where id='bf300000-0000-0000-0000-000000000001';
  raise exception 'FAILED: non-finite latitude accepted';
 exception when check_violation then null; end;
end $$;
select pg_temp.check_pin((select name='Renamed pond' and pin_latitude=16.513 from public.ponds
 where id='bf300000-0000-0000-0000-000000000001'),'Failed edit rolls back all changes');
select pg_temp.check_pin(not exists(select 1 from public.ponds where id='bf300000-0000-0000-0000-000000000099'),
 'Failed creation leaves no partial pond');
-- Legacy mapped ponds retain their geometry when only name/depth/location changes.
select public.create_pond_with_initial_costs(jsonb_build_object('id','bf300000-0000-0000-0000-000000000002',
 'farm_id','bf200000-0000-0000-0000-000000000001','name','Legacy mapped pond','species','VANNAMEI',
 'depth',5,'depth_unit','feet','boundary_geojson',
 '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]} '::jsonb),null,null);
select public.edit_pond_details('bf300000-0000-0000-0000-000000000002','Legacy renamed',
 (select round(area,2) from public.ponds where id='bf300000-0000-0000-0000-000000000002'),'acre',5,'feet');
select pg_temp.check_pin((select boundary_geojson is not null from public.ponds
 where id='bf300000-0000-0000-0000-000000000002'),'Ordinary edit preserves historical boundary');
select set_config('request.jwt.claim.sub','bf100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.edit_pond_details_with_location('bf300000-0000-0000-0000-000000000001','Intruder',2,'acre',5,'feet',null,0,0);
  raise exception 'FAILED: another farmer edited the location';
 exception when insufficient_privilege then null; end;
end $$;
select pg_temp.check_pin(not exists(select 1 from public.ponds where id='bf300000-0000-0000-0000-000000000001'),
 'Other farmers cannot read the pin');
select set_config('request.jwt.claim.sub','bf100000-0000-0000-0000-000000000001',true);
select public.reset_farm_data_completely('bf400000-0000-0000-0000-000000000001','bf200000-0000-0000-0000-000000000001','Pin farm');
select pg_temp.check_pin(not exists(select 1 from public.ponds where pin_latitude=16.513 and pin_longitude=81.472),
 'Complete farm reset clears pond pins together with deleted pond setup');
rollback;
