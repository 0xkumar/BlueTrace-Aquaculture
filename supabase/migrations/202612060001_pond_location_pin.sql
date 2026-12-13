-- A pond pin is independent of boundary geometry and measured area.
begin;
alter table public.ponds
 add column if not exists pin_latitude double precision,
 add column if not exists pin_longitude double precision,
 add column if not exists pin_updated_at timestamptz;
alter table public.ponds drop constraint if exists pond_location_pin_complete;
alter table public.ponds add constraint pond_location_pin_complete check (
 (pin_latitude is null and pin_longitude is null and pin_updated_at is null) or
 (pin_latitude is not null and pin_longitude is not null and pin_updated_at is not null
  and pin_latitude between -90 and 90 and pin_longitude between -180 and 180));
comment on column public.ponds.pin_latitude is 'Farmer-confirmed pond pin; independent of pond area and geographic boundary.';
create or replace function public.touch_pond_location_pin() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.pin_latitude is null and new.pin_longitude is null then new.pin_updated_at:=null;
 elsif tg_op='INSERT' then new.pin_updated_at:=now();
 elsif new.pin_latitude is distinct from old.pin_latitude or new.pin_longitude is distinct from old.pin_longitude
 then new.pin_updated_at:=clock_timestamp();
 else new.pin_updated_at:=old.pin_updated_at; end if;
 return new;
end $$;
revoke all on function public.touch_pond_location_pin() from public,anon,authenticated;
drop trigger if exists pond_location_pin_touched on public.ponds;
create trigger pond_location_pin_touched before insert or update on public.ponds
 for each row execute function public.touch_pond_location_pin();
grant update(pin_latitude,pin_longitude) on public.ponds to authenticated;

-- Preserve historical geometry for ordinary name/depth/location edits. An
-- explicit size correction still switches to the existing manual-area flow.
create or replace function public.edit_pond_details(
  p_pond_id uuid,p_name text,p_area numeric,p_area_unit text,p_depth numeric,p_depth_unit text,
  p_location_text text default null
) returns uuid language plpgsql security definer set search_path='' as $$
declare p public.ponds; f uuid; keep_boundary boolean;
begin
  select farm_id into f from public.ponds where id=p_pond_id;
  perform 1 from public.farms where id=f and owner_user_id=auth.uid() and archived_at is null for update;
  if not found or not public.has_app_data_access() then
    raise exception 'Only the farm owner can edit this pond' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  if p.farm_id is distinct from f then raise exception 'Pond details changed. Reopen Edit Pond.' using errcode='40001'; end if;
  if nullif(btrim(p_name),'') is null or length(btrim(p_name))>120
    or p_area is null or p_area<=0 or p_area<>trunc(p_area,2)
    or p_area_unit is null or p_area_unit not in ('acre','hectare')
    or p_depth is null or p_depth<=0 or p_depth_unit is null or p_depth_unit not in ('feet','meters')
    or (p_location_text is not null and length(btrim(p_location_text))>160) then
    raise exception 'Enter a pond name, valid size and depth with their units' using errcode='22023'; end if;
  keep_boundary:=p.boundary_geojson is not null and p.area_unit=p_area_unit and round(p.area,2)=p_area;
  update public.ponds set name=btrim(p_name),area=case when keep_boundary then p.area else p_area end,
    area_unit=p_area_unit,depth=p_depth,depth_unit=p_depth_unit,
    boundary_geojson=case when keep_boundary then p.boundary_geojson else null end,
    location_text=case when p_location_text is null then location_text else nullif(btrim(p_location_text),'') end where id=p.id;
  -- validate_pond_boundary derives m²/meters used by density and water volume.
  perform public.refresh_feed_derived_biomass(p.id);
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(),'POND_EDITED','pond',p.id,to_jsonb(p),
      (select to_jsonb(updated) from public.ponds updated where updated.id=p.id));
  return p.id;
end $$;
revoke all on function public.edit_pond_details(uuid,text,numeric,text,numeric,text,text) from public,anon,authenticated;
grant execute on function public.edit_pond_details(uuid,text,numeric,text,numeric,text,text) to authenticated;


-- Separate RPC names avoid overload ambiguity and fail clearly against an
-- un-upgraded database instead of silently ignoring a submitted pin.
create or replace function public.create_pond_with_location(
 p_pond jsonb,p_total_pl_price numeric,p_transportation_other_expenses numeric
) returns uuid language plpgsql security invoker set search_path='' as $$
declare pond_id uuid; lat double precision; lng double precision;
begin
 if jsonb_typeof(p_pond->'pin_latitude') is distinct from 'number' or
    jsonb_typeof(p_pond->'pin_longitude') is distinct from 'number' then
  raise exception 'Choose a valid pond location' using errcode='22023'; end if;
 lat:=(p_pond->>'pin_latitude')::double precision; lng:=(p_pond->>'pin_longitude')::double precision;
 if lat not between -90 and 90 or lng not between -180 and 180 then
  raise exception 'Choose a valid pond location' using errcode='22023'; end if;
 pond_id:=public.create_pond_with_initial_costs(p_pond,p_total_pl_price,p_transportation_other_expenses);
 update public.ponds set pin_latitude=lat,pin_longitude=lng where id=pond_id;
 if not found then raise exception 'Pond location was not saved' using errcode='42501'; end if;
 return pond_id;
end $$;
revoke all on function public.create_pond_with_location(jsonb,numeric,numeric) from public,anon;
grant execute on function public.create_pond_with_location(jsonb,numeric,numeric) to authenticated;

create or replace function public.edit_pond_details_with_location(
 p_pond_id uuid,p_name text,p_area numeric,p_area_unit text,p_depth numeric,p_depth_unit text,
 p_location_text text,p_pin_latitude double precision,p_pin_longitude double precision
) returns uuid language plpgsql security invoker set search_path='' as $$
begin
 if p_pin_latitude is null or p_pin_longitude is null or
    p_pin_latitude not between -90 and 90 or p_pin_longitude not between -180 and 180 then
  raise exception 'Choose a valid pond location' using errcode='22023'; end if;
 -- The existing owner-only function locks the farm and pond and audits the
 -- complete edit; the pin update shares its transaction and row lock.
 perform public.edit_pond_details(p_pond_id,p_name,p_area,p_area_unit,p_depth,p_depth_unit,p_location_text);
 update public.ponds set pin_latitude=p_pin_latitude,pin_longitude=p_pin_longitude where id=p_pond_id;
 if not found then raise exception 'Pond location was not saved' using errcode='42501'; end if;
 return p_pond_id;
end $$;
revoke all on function public.edit_pond_details_with_location(uuid,text,numeric,text,numeric,text,text,double precision,double precision) from public,anon;
grant execute on function public.edit_pond_details_with_location(uuid,text,numeric,text,numeric,text,text,double precision,double precision) to authenticated;

create or replace function public.audit_pond_location_pin() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if (tg_op='INSERT' and new.pin_latitude is not null) or
    (tg_op='UPDATE' and (old.pin_latitude is distinct from new.pin_latitude or old.pin_longitude is distinct from new.pin_longitude)) then
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
   values(auth.uid(),'POND_LOCATION_UPDATED','pond',new.id,
    case when tg_op='UPDATE' then jsonb_build_object('latitude',old.pin_latitude,'longitude',old.pin_longitude) else null end,
    jsonb_build_object('latitude',new.pin_latitude,'longitude',new.pin_longitude));
 end if;
 return new;
end $$;
revoke all on function public.audit_pond_location_pin() from public,anon,authenticated;
drop trigger if exists pond_location_pin_audit on public.ponds;
create trigger pond_location_pin_audit after insert or update on public.ponds
 for each row execute function public.audit_pond_location_pin();

notify pgrst,'reload schema';
commit;
