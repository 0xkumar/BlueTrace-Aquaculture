\set ON_ERROR_STOP on
begin;

create function pg_temp.assert_location(ok boolean, label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAILED: %', label; end if; end $$;
create function pg_temp.pond_input(pond_number integer) returns jsonb language sql as $$
 select jsonb_build_object(
   'id','ca300000-0000-0000-0000-' || lpad(pond_number::text,12,'0'),
   'farm_id','ca200000-0000-0000-0000-000000000001',
   'name','Optional location pond ' || pond_number,
   'species','VANNAMEI','area',1.25,'area_unit','acre','depth',5,'depth_unit','feet'
 );
$$;

insert into auth.users(id,phone,raw_user_meta_data) values
 ('ca100000-0000-0000-0000-000000000001','+919700019101','{"full_name":"Location owner"}'),
 ('ca100000-0000-0000-0000-000000000002','+919700019102','{"full_name":"Location stranger"}'),
 ('ca100000-0000-0000-0000-000000000003','+919700019103','{"full_name":"Location manager"}');
insert into public.farms(id,name,owner_user_id) values
 ('ca200000-0000-0000-0000-000000000001','Optional location farm','ca100000-0000-0000-0000-000000000001');
insert into public.farm_members(farm_id,user_id,role,default_permission_level) values
 ('ca200000-0000-0000-0000-000000000001','ca100000-0000-0000-0000-000000000003','MANAGER','WRITE');

select pg_temp.assert_location(
 not has_function_privilege('anon','public.create_pond_with_location_text(jsonb,numeric,numeric)','EXECUTE')
 and has_function_privilege('authenticated','public.create_pond_with_location_text(jsonb,numeric,numeric)','EXECUTE')
 and not has_column_privilege('authenticated','public.ponds','location_text','UPDATE')
 and not (select prosecdef from pg_proc where oid='public.create_pond_with_location_text(jsonb,numeric,numeric)'::regprocedure),
 'Location creation uses existing RLS without granting location updates or anonymous execution');

select set_config('request.jwt.claim.sub','ca100000-0000-0000-0000-000000000001',true);
set local role authenticated;

-- The production Create Pond path: map boundary, optional text and manual size.
select public.create_pond_with_location_text(pg_temp.pond_input(1) || jsonb_build_object(
 'location_text','  North inlet, Nellore  ',
 'map_boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb
),125,30);
select pg_temp.assert_location((select location_text='North inlet, Nellore'
 and map_boundary_geojson is not null and map_boundary_updated_at is not null
 and pin_latitude between 16 and 16.001 and pin_longitude between 81 and 81.001
 and area=1.25 and area_square_meters=5058.570528 and depth=5 and depth_meters=1.524
 and boundary_geojson is null and stocking_date is null and purchased_pl=0 and bonus_pl=0
 from public.ponds where id='ca300000-0000-0000-0000-000000000001'),
 'Map and trimmed optional location persist without changing size, depth or stocking');
select pg_temp.assert_location((select count(*)=2 and sum(amount)=155 from public.manual_expenses
 where pond_id='ca300000-0000-0000-0000-000000000001'),
 'Location creation preserves initial expense accounting');
select pg_temp.assert_location(
 public.get_pond_edit_context('ca300000-0000-0000-0000-000000000001')->'pond'->>'location_text'='North inlet, Nellore',
 'Created location is returned by the existing Edit Pond context');

-- The same atomic entry point remains compatible with pin and unmapped callers.
select public.create_pond_with_location_text(pg_temp.pond_input(2) || jsonb_build_object(
 'location_text','  East gate  ','pin_latitude',16.512,'pin_longitude',81.471),null,null);
select pg_temp.assert_location((select location_text='East gate' and pin_latitude=16.512
 and pin_longitude=81.471 and area=1.25 and depth=5 and map_boundary_geojson is null
 from public.ponds where id='ca300000-0000-0000-0000-000000000002'),
 'Pin creation preserves both descriptive and geographic locations');
select public.create_pond_with_location_text(pg_temp.pond_input(3) || jsonb_build_object(
 'location_text','  South road  ','map_boundary_geojson',null,'pin_latitude',null,'pin_longitude',null),null,null);
select pg_temp.assert_location((select location_text='South road' and pin_latitude is null
 and map_boundary_geojson is null and area=1.25 and depth=5
 from public.ponds where id='ca300000-0000-0000-0000-000000000003'),
 'Ordinary creation accepts text without a pin or boundary');

-- Existing callers can omit the new optional field, explicitly send null or blank it.
select public.create_pond_with_initial_costs(pg_temp.pond_input(4),null,null);
select public.create_pond_with_initial_costs(pg_temp.pond_input(5) || jsonb_build_object('location_text',null),null,null);
select public.create_pond_with_initial_costs(pg_temp.pond_input(6) || jsonb_build_object('location_text','   '),null,null);
select pg_temp.assert_location((select count(*)=3 and bool_and(location_text is null) from public.ponds
 where id in ('ca300000-0000-0000-0000-000000000004','ca300000-0000-0000-0000-000000000005','ca300000-0000-0000-0000-000000000006')),
 'Omitted, null and blank locations remain optional and are stored as null');
select public.create_pond_with_boundary_location(pg_temp.pond_input(7) || jsonb_build_object(
 'map_boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select public.create_pond_with_location(pg_temp.pond_input(8) || jsonb_build_object('pin_latitude',16,'pin_longitude',81),null,null);
select pg_temp.assert_location((select count(*)=2 and bool_and(location_text is null) from public.ponds
 where id in ('ca300000-0000-0000-0000-000000000007','ca300000-0000-0000-0000-000000000008')),
 'Existing boundary and pin RPC signatures remain compatible without location text');
select public.create_pond_with_location_text(pg_temp.pond_input(9) || jsonb_build_object('location_text',repeat('x',160)),null,null);
select pg_temp.assert_location((select length(location_text)=160 from public.ponds
 where id='ca300000-0000-0000-0000-000000000009'),'A 160-character location is accepted');
select public.create_pond_with_initial_costs(pg_temp.pond_input(10) || jsonb_build_object('location_text','  Base caller location  '),null,null);
select pg_temp.assert_location((select location_text='Base caller location' from public.ponds
 where id='ca300000-0000-0000-0000-000000000010'),'Base creation stores optional text in the original INSERT');
select public.create_pond_with_location_text((pg_temp.pond_input(11)-array['area','area_unit','depth','depth_unit']) || jsonb_build_object(
 'location_text','Legacy geometry caller',
 'boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16]]]}'::jsonb),null,null);
select pg_temp.assert_location((select location_text='Legacy geometry caller' and boundary_geojson is not null
 and area_square_meters>0 and depth is null from public.ponds
 where id='ca300000-0000-0000-0000-000000000011'),
 'Historical area-derived geometry callers do not need a side-effecting pond edit');

-- Invalid text is rejected by both the distinct RPC and the original base RPC.
do $$
declare bad_value jsonb; entry_number integer:=70;
begin
 for bad_value in select value from jsonb_array_elements('[42,true,{},[]]'::jsonb) loop
  begin
   perform public.create_pond_with_location_text(pg_temp.pond_input(entry_number) || jsonb_build_object('location_text',bad_value),125,30);
   raise exception 'FAILED: non-string optional location accepted';
  exception when sqlstate '22023' then null; end;
  begin
   perform public.create_pond_with_initial_costs(pg_temp.pond_input(entry_number+10) || jsonb_build_object('location_text',bad_value),125,30);
   raise exception 'FAILED: base creation accepted non-string location';
  exception when sqlstate '22023' then null; end;
  entry_number:=entry_number+1;
 end loop;
 begin
  perform public.create_pond_with_location_text(pg_temp.pond_input(90) || jsonb_build_object('location_text',repeat('x',161)),125,30);
  raise exception 'FAILED: overlong optional location accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.create_pond_with_initial_costs(pg_temp.pond_input(91) || jsonb_build_object('location_text',repeat('x',161)),125,30);
  raise exception 'FAILED: base creation accepted overlong location';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.create_pond_with_location_text(pg_temp.pond_input(92),null,null);
  raise exception 'FAILED: distinct location RPC accepted omitted location';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.create_pond_with_location_text(pg_temp.pond_input(93) || jsonb_build_object('location_text','  '),null,null);
  raise exception 'FAILED: distinct location RPC accepted blank location';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.create_pond_with_location_text(pg_temp.pond_input(94) || jsonb_build_object('location_text',null),null,null);
  raise exception 'FAILED: distinct location RPC accepted null location';
 exception when sqlstate '22023' then null; end;
 -- Failure after the initial INSERT must roll back the pond, text and expenses.
 begin
  perform public.create_pond_with_location_text(pg_temp.pond_input(95) || jsonb_build_object(
   'location_text','Must roll back',
   'map_boundary_geojson','{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81,16]]]}'::jsonb),125,30);
  raise exception 'FAILED: invalid map boundary accepted';
 exception when sqlstate '22023' then null; end;
 begin
  perform public.create_pond_with_location_text(pg_temp.pond_input(96) || jsonb_build_object(
   'location_text','Incomplete pin','pin_latitude',16),125,30);
  raise exception 'FAILED: incomplete pin accepted';
 exception when sqlstate '22023' then null; end;
end $$;
select pg_temp.assert_location((select count(*)=11 from public.ponds
 where farm_id='ca200000-0000-0000-0000-000000000001')
 and (select count(*)=2 from public.manual_expenses where pond_id in
   (select id from public.ponds where farm_id='ca200000-0000-0000-0000-000000000001')),
 'Rejected text and geometry leave no partial ponds or expense records');

select set_config('request.jwt.claim.sub','ca100000-0000-0000-0000-000000000002',true);
do $$ begin
 begin
  perform public.create_pond_with_location_text(pg_temp.pond_input(97) || jsonb_build_object('location_text','Other farm intrusion'),null,null);
  raise exception 'FAILED: another farmer created a pond in this farm';
 exception when insufficient_privilege then null; end;
end $$;
select pg_temp.assert_location(not exists(select 1 from public.ponds
 where farm_id='ca200000-0000-0000-0000-000000000001'),'Other farmers cannot read the created locations');
select set_config('request.jwt.claim.sub','ca100000-0000-0000-0000-000000000003',true);
do $$ begin
 begin
  perform public.create_pond_with_location_text(pg_temp.pond_input(98) || jsonb_build_object('location_text','Manager creation'),null,null);
  raise exception 'FAILED: manager created an owner-only pond';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','ca100000-0000-0000-0000-000000000001',true);
select pg_temp.assert_location((select count(*)=11 from public.ponds
 where farm_id='ca200000-0000-0000-0000-000000000001'),
 'Denied creation leaves the owner ponds unchanged');

rollback;
