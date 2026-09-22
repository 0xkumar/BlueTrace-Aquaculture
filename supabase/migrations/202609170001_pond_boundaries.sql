-- WGS84 pond boundaries. Existing ponds keep their legacy area until mapped;
-- new ponds must have a farmer-confirmed boundary. No client area is trusted.
create schema if not exists extensions;
create extension if not exists postgis with schema extensions;

alter table public.ponds
  add column boundary_geojson jsonb,
  add column centroid_latitude double precision,
  add column centroid_longitude double precision,
  add column area_square_meters double precision,
  add column area_acres double precision generated always as (area_square_meters / 4046.8564224) stored,
  add column area_hectares double precision generated always as (area_square_meters / 10000.0) stored,
  add column location_created_at timestamptz,
  add column location_updated_at timestamptz,
  add constraint pond_boundary_complete check (
    (boundary_geojson is null and area_square_meters is null and centroid_latitude is null
      and centroid_longitude is null and location_created_at is null and location_updated_at is null)
    or
    (boundary_geojson is not null and area_square_meters between 1 and 100000000
      and centroid_latitude between -90 and 90 and centroid_longitude between -180 and 180
      and location_created_at is not null and location_updated_at is not null)
  );

comment on column public.ponds.boundary_geojson is 'GeoJSON Polygon, EPSG:4326, one closed exterior ring in longitude/latitude order.';
comment on column public.ponds.area_square_meters is 'Authoritative area calculated by PostGIS ST_Area on WGS84 geography, using the spheroid.';

create function public.calculate_pond_boundary(p_boundary jsonb)
returns jsonb language plpgsql immutable strict set search_path = '' as $$
declare
  v_ring jsonb;
  v_pair jsonb;
  v_count integer;
  v_geom extensions.geometry;
  v_center extensions.geometry;
  v_area double precision;
begin
  if jsonb_typeof(p_boundary) is distinct from 'object'
     or p_boundary->>'type' is distinct from 'Polygon'
     or p_boundary ? 'crs'
     or jsonb_typeof(p_boundary->'coordinates') is distinct from 'array' then
    raise exception using errcode='22023', message='A pond boundary must be a WGS84 GeoJSON Polygon.';
  end if;
  if jsonb_array_length(p_boundary->'coordinates') <> 1 then
    raise exception using errcode='22023', message='A pond must have one exterior boundary without holes.';
  end if;
  v_ring := p_boundary->'coordinates'->0;
  if jsonb_typeof(v_ring) is distinct from 'array' then
    raise exception using errcode='22023', message='The boundary coordinates must be an array.';
  end if;
  v_count := jsonb_array_length(v_ring);
  if v_count < 4 or v_count > 501 or v_ring->0 is distinct from v_ring->(v_count-1) then
    raise exception using errcode='22023', message='A closed pond boundary must contain 3 to 500 corners.';
  end if;
  for v_pair in select value from jsonb_array_elements(v_ring) loop
    if jsonb_typeof(v_pair) is distinct from 'array' then
      raise exception using errcode='22023', message='Each coordinate must contain longitude and latitude.';
    end if;
    if jsonb_array_length(v_pair) <> 2
       or jsonb_typeof(v_pair->0) is distinct from 'number'
       or jsonb_typeof(v_pair->1) is distinct from 'number' then
      raise exception using errcode='22023', message='Each coordinate must contain two numeric values: longitude, latitude.';
    end if;
    -- Numeric comparisons happen before conversion to floating point, so huge
    -- JSON numbers are rejected instead of overflowing or being coerced.
    if (v_pair->>0)::numeric not between -180 and 180
       or (v_pair->>1)::numeric not between -90 and 90 then
      raise exception using errcode='22023', message='Boundary coordinates are outside WGS84 longitude/latitude limits.';
    end if;
  end loop;
  if (select count(distinct value) from jsonb_array_elements(v_ring)) <> v_count-1 then
    raise exception using errcode='22023', message='Boundary corners must not overlap.';
  end if;
  if (select max((value->>0)::numeric)-min((value->>0)::numeric)
      from jsonb_array_elements(v_ring)) > 180 then
    raise exception using errcode='22023', message='The pond must fit within one local map area.';
  end if;
  v_geom := extensions.st_setsrid(extensions.st_geomfromgeojson(
      jsonb_build_object('type','Polygon','coordinates',jsonb_build_array(v_ring))),4326);
  if not extensions.st_isvalid(v_geom) or extensions.st_isempty(v_geom) then
    raise exception using errcode='22023', message='The pond boundary is invalid: edges must not cross or collapse.';
  end if;
  v_geom := extensions.st_forcepolygonccw(v_geom);
  v_area := extensions.st_area(v_geom::extensions.geography, true);
  if v_area not between 1 and 100000000 then
    raise exception using errcode='22023', message='Pond area must be between 1 and 100,000,000 square meters.';
  end if;
  v_center := extensions.st_centroid(v_geom::extensions.geography, true)::extensions.geometry;
  return jsonb_build_object(
    'boundary_geojson', extensions.st_asgeojson(v_geom,15,0)::jsonb,
    'area_square_meters', v_area,
    'centroid_latitude', extensions.st_y(v_center),
    'centroid_longitude', extensions.st_x(v_center)
  );
end $$;

create function public.validate_pond_boundary()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_values jsonb;
begin
  if new.boundary_geojson is null then
    if tg_op = 'INSERT' then
      raise exception using errcode='22023', message='Mark the pond on the map and confirm its boundary before saving.';
    end if;
    if old.boundary_geojson is not null then
      raise exception using errcode='22023', message='A saved pond boundary cannot be removed. Replace it with a valid boundary.';
    end if;
    -- Legacy unmapped ponds remain editable, but derived fields cannot be forged.
    new.area_square_meters := null;
    new.centroid_latitude := null;
    new.centroid_longitude := null;
    new.location_created_at := null;
    new.location_updated_at := null;
    return new;
  end if;
  v_values := public.calculate_pond_boundary(new.boundary_geojson);
  new.boundary_geojson := v_values->'boundary_geojson';
  new.area_square_meters := (v_values->>'area_square_meters')::double precision;
  new.centroid_latitude := (v_values->>'centroid_latitude')::double precision;
  new.centroid_longitude := (v_values->>'centroid_longitude')::double precision;
  -- Preserve the old area fields for older reports; the source remains m².
  new.area := round((new.area_square_meters / 4046.8564224)::numeric,3);
  new.area_unit := 'acre';
  if tg_op = 'INSERT' then
    new.location_created_at := now();
    new.location_updated_at := now();
  else
    new.location_created_at := coalesce(old.location_created_at, now());
    new.location_updated_at := case
      when new.boundary_geojson is distinct from old.boundary_geojson then now()
      else old.location_updated_at end;
  end if;
  return new;
end $$;

create trigger ponds_validate_boundary before insert or update on public.ponds
  for each row execute function public.validate_pond_boundary();

create function public.audit_pond_boundary()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.boundary_geojson is not null and (tg_op='INSERT' or
      new.boundary_geojson is distinct from old.boundary_geojson) then
    insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(), 'POND_BOUNDARY_SAVED', 'pond', new.id,
      case when tg_op='UPDATE' then jsonb_build_object('boundary_geojson',old.boundary_geojson,
        'area_square_meters',old.area_square_meters) else null end,
      jsonb_build_object('boundary_geojson',new.boundary_geojson,
        'area_square_meters',new.area_square_meters));
  end if;
  return new;
end $$;
create trigger ponds_audit_boundary after insert or update on public.ponds
  for each row execute function public.audit_pond_boundary();

-- Helpers only run through the trigger; existing pond RLS governs read/write.
revoke all on function public.calculate_pond_boundary(jsonb) from public, anon, authenticated;
revoke all on function public.validate_pond_boundary() from public, anon, authenticated;
revoke all on function public.audit_pond_boundary() from public, anon, authenticated;
