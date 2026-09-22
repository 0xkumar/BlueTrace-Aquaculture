begin;
create extension if not exists pgtap with schema extensions;
set local search_path=public,extensions;
select no_plan();

select has_column('public','ponds','boundary_geojson','pond stores its WGS84 polygon');
select has_column('public','ponds','area_square_meters','pond stores authoritative square meters');
select has_column('public','ponds','area_acres','acres are derived');
select has_column('public','ponds','area_hectares','hectares are derived');
select has_column('public','ponds','centroid_latitude','pond stores centroid latitude');
select has_column('public','ponds','centroid_longitude','pond stores centroid longitude');
select has_column('public','ponds','location_created_at','pond stores location creation time');
select has_column('public','ponds','location_updated_at','pond stores location update time');

create temporary table pond_boundary_fixture as select
  '{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16.001],[81,16.001],[81,16]]]}'::jsonb as boundary;
grant select on pond_boundary_fixture to authenticated;

select ok((calculate_pond_boundary(boundary)->>'area_square_meters')::double precision between 11830 and 11860,
  'WGS84 geographic area matches the expected ~11,845 square meters at latitude 16') from pond_boundary_fixture;
select ok(abs((calculate_pond_boundary(boundary)->>'area_square_meters')::double precision -
  (calculate_pond_boundary('{"type":"Polygon","coordinates":[[[81,16],[81,16.001],[81.001,16.001],[81.001,16],[81,16]]]}')->>'area_square_meters')::double precision) < .001,
  'clockwise and counterclockwise rings have the same area') from pond_boundary_fixture;
select ok((calculate_pond_boundary(boundary)->>'centroid_latitude')::double precision between 16 and 16.001,
  'centroid latitude lies in the rectangle') from pond_boundary_fixture;
select ok((calculate_pond_boundary(boundary)->>'centroid_longitude')::double precision between 81 and 81.001,
  'centroid longitude lies in the rectangle') from pond_boundary_fixture;
select lives_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[[[81,16],[81.002,16],[81.001,16.001],[81.002,16.002],[81,16.002],[81,16]]]}')$$,
  'concave pond boundaries are accepted');
select throws_ok($$select calculate_pond_boundary('{"type":"Point","coordinates":[81,16]}')$$,'22023',null,'non-polygons rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[]}')$$,'22023',null,'empty ring rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81,16]]]}')$$,'22023',null,'fewer than three vertices rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81,16.001],[81,16.002]]]}')$$,'22023',null,'unclosed rings rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[[[81,16],[81.001,16.001],[81.001,16],[81,16.001],[81,16]]]}')$$,'22023',null,'self-intersections rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.002,16],[81,16]]]}')$$,'22023',null,'collinear points rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[[[81,16],[81.001,16],[81.001,16],[81,16.001],[81,16]]]}')$$,'22023',null,'duplicate corners rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[[[181,16],[81.001,16],[81,16.001],[181,16]]]}')$$,'22023',null,'longitude outside WGS84 rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[[[81,91],[81.001,16],[81,16.001],[81,91]]]}')$$,'22023',null,'latitude outside WGS84 rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[[["NaN",16],[81.001,16],[81,16.001],["NaN",16]]]}')$$,'22023',null,'non-numeric coordinates rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[[[81,16,0],[81.001,16],[81,16.001],[81,16,0]]]}')$$,'22023',null,'third dimensions rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","crs":{"type":"name","properties":{"name":"EPSG:3857"}},"coordinates":[[[81,16],[81.001,16],[81,16.001],[81,16]]]}')$$,'22023',null,'alternative coordinate systems rejected');
select throws_ok($$select calculate_pond_boundary(jsonb_build_object('type','Polygon','coordinates',jsonb_build_array(boundary->'coordinates'->0,boundary->'coordinates'->0))) from pond_boundary_fixture$$,'22023',null,'holes rejected');
select throws_ok($$select calculate_pond_boundary('{"type":"Polygon","coordinates":[[[0,0],[5,0],[5,5],[0,0]]]}')$$,'22023',null,'unreasonable pond area rejected');

insert into auth.users(id,phone,raw_user_meta_data) values
  ('10000000-0000-0000-0000-000000000001','+910000000001','{"full_name":"Boundary Test Owner"}'),
  ('10000000-0000-0000-0000-000000000002','+910000000002','{"full_name":"Other Test Farmer"}');
insert into public.farms(id,owner_user_id,name) values
  ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','Boundary test farm'),
  ('20000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000002','Other farm');

-- Model a pre-migration row; enabling the new trigger must not break its updates.
alter table public.ponds disable trigger ponds_validate_boundary;
insert into public.ponds(id,farm_id,name,species,stocking_date,purchased_pl,created_by,area,area_unit)
values('30000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000001','Legacy pond','VANNAMEI',current_date,100000,'10000000-0000-0000-0000-000000000001',2,'acre');
alter table public.ponds enable trigger ponds_validate_boundary;

select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000001',true);
set local role authenticated;
select lives_ok($$insert into public.ponds(id,farm_id,name,species,stocking_date,purchased_pl,created_by,
    boundary_geojson,area_square_meters,centroid_latitude,centroid_longitude,location_created_at,location_updated_at)
  select '30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Mapped pond','VANNAMEI',current_date,100000,
    '10000000-0000-0000-0000-000000000001',boundary,1,0,0,'2000-01-01','2000-01-01' from pond_boundary_fixture$$,
  'farmer can create a pond with a valid boundary');
select ok(area_square_meters between 11830 and 11860,'submitted area is replaced by the server area') from public.ponds where name='Mapped pond';
select ok(centroid_latitude > 16 and centroid_longitude > 81,'submitted centroid is replaced by the server centroid') from public.ponds where name='Mapped pond';
select is(location_created_at,now(),'location creation timestamp is server assigned') from public.ponds where name='Mapped pond';
select is(location_updated_at,now(),'location update timestamp is server assigned') from public.ponds where name='Mapped pond';
select ok(abs(area_acres * 4046.8564224 - area_square_meters) < .00001,'acres are derived correctly') from public.ponds where name='Mapped pond';
select ok(abs(area_hectares * 10000 - area_square_meters) < .00001,'hectares are derived correctly') from public.ponds where name='Mapped pond';
select throws_ok($$insert into public.ponds(farm_id,name,species,stocking_date,purchased_pl,created_by)
  values('20000000-0000-0000-0000-000000000001','Unmapped pond','VANNAMEI',current_date,1,'10000000-0000-0000-0000-000000000001')$$,
  '22023',null,'new ponds cannot bypass boundary confirmation');
select throws_ok($$update public.ponds set boundary_geojson=null where name='Mapped pond'$$,'22023',null,'saved boundary cannot be erased');
select lives_ok($$update public.ponds set area_square_meters=1,area=999,location_updated_at='2000-01-01' where name='Mapped pond'$$,
  'derived fields are recomputed on every write');
select ok(area_square_meters > 11830 and area < 3 and location_updated_at=now(),
  'tampering with area and timestamps has no effect') from public.ponds where name='Mapped pond';
select lives_ok($$update public.ponds set notes='Still editable' where name='Legacy pond'$$,'legacy ponds remain editable');
select ok(boundary_geojson is null and area=2,'legacy area is preserved without inventing a boundary') from public.ponds where name='Legacy pond';
select lives_ok($$update public.ponds set boundary_geojson=(select boundary from pond_boundary_fixture) where name='Legacy pond'$$,
  'an existing unmapped pond can be mapped');
select ok(boundary_geojson is not null and area_square_meters>11830,'mapping an existing pond computes its area') from public.ponds where name='Legacy pond';
select throws_ok($$insert into public.ponds(farm_id,name,species,stocking_date,purchased_pl,created_by,boundary_geojson)
  select '20000000-0000-0000-0000-000000000002','Unauthorized pond','VANNAMEI',current_date,100000,
    '10000000-0000-0000-0000-000000000001',boundary from pond_boundary_fixture$$,
  '42501',null,'farmer cannot create a pond in another farm');

reset role;
select ok(exists(select 1 from public.audit_logs where action='POND_BOUNDARY_SAVED'
  and entity_id='30000000-0000-0000-0000-000000000001'),'boundary save is audited');
select set_config('request.jwt.claim.sub','10000000-0000-0000-0000-000000000002',true);
set local role authenticated;
select is((select count(*)::integer from public.ponds where id='30000000-0000-0000-0000-000000000001'),0,
  'another farmer cannot read private pond coordinates');
with changed as (update public.ponds set boundary_geojson=(select boundary from pond_boundary_fixture)
  where id='30000000-0000-0000-0000-000000000001' returning id)
select is((select count(*)::integer from changed),0,'another farmer cannot change the boundary');
reset role;
select * from finish();
rollback;
