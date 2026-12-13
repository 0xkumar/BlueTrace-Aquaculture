-- Store a farmer-confirmed location outline independently of entered pond size.
-- Old clients, old pins and historical area-derived boundaries remain compatible.
begin;
alter table public.ponds
 add column if not exists map_boundary_geojson jsonb,
 add column if not exists map_boundary_updated_at timestamptz;

create or replace function public.validate_pond_boundary_location() returns trigger
language plpgsql security definer set search_path='' as $$
declare calculated jsonb;
begin
 -- A size correction may detach historical area-derived geometry. Keep that
 -- outline as location data, using the locked server row rather than a stale
 -- client copy. Modern location outlines are already independent of size.
 if tg_op='UPDATE' and new.map_boundary_geojson is null and old.map_boundary_geojson is null
    and new.boundary_geojson is null and old.boundary_geojson is not null then
  new.map_boundary_geojson:=old.boundary_geojson;
 end if;
 if new.map_boundary_geojson is null then
  if tg_op='UPDATE' and old.map_boundary_geojson is not null then
   raise exception 'Replace the pond boundary with a valid outline' using errcode='22023';
  end if;
  new.map_boundary_updated_at:=null;
 elsif tg_op='INSERT' or new.map_boundary_geojson is distinct from old.map_boundary_geojson then
  calculated:=public.calculate_pond_boundary(new.map_boundary_geojson);
  new.map_boundary_geojson:=calculated->'boundary_geojson';
  new.map_boundary_updated_at:=clock_timestamp();
  new.pin_latitude:=(calculated->>'centroid_latitude')::double precision;
  new.pin_longitude:=(calculated->>'centroid_longitude')::double precision;
 else
  new.map_boundary_updated_at:=old.map_boundary_updated_at;
 end if;
 return new;
end $$;
revoke all on function public.validate_pond_boundary_location() from public,anon,authenticated;
-- Alphabetical ordering derives the pin before its timestamp trigger runs.
drop trigger if exists pond_location_boundary_validate on public.ponds;
create trigger pond_location_boundary_validate before insert or update on public.ponds
 for each row execute function public.validate_pond_boundary_location();
grant update(map_boundary_geojson) on public.ponds to authenticated;

create or replace function public.create_pond_with_boundary_location(
 p_pond jsonb,p_total_pl_price numeric,p_transportation_other_expenses numeric
) returns uuid language plpgsql security invoker set search_path='' as $$
declare pond_id uuid;
begin
 if p_pond->'map_boundary_geojson' is null or p_pond->'map_boundary_geojson'='null'::jsonb then
  raise exception 'Draw and confirm the pond boundary' using errcode='22023'; end if;
 pond_id:=public.create_pond_with_initial_costs(p_pond,p_total_pl_price,p_transportation_other_expenses);
 update public.ponds set map_boundary_geojson=p_pond->'map_boundary_geojson' where id=pond_id;
 if not found then raise exception 'Pond boundary was not saved' using errcode='42501'; end if;
 return pond_id;
end $$;
revoke all on function public.create_pond_with_boundary_location(jsonb,numeric,numeric) from public,anon;
grant execute on function public.create_pond_with_boundary_location(jsonb,numeric,numeric) to authenticated;

create or replace function public.edit_pond_details_with_boundary_location(
 p_pond_id uuid,p_name text,p_area numeric,p_area_unit text,p_depth numeric,p_depth_unit text,
 p_location_text text,p_map_boundary jsonb
) returns uuid language plpgsql security invoker set search_path='' as $$
begin
 if p_map_boundary is null or p_map_boundary='null'::jsonb then
  raise exception 'Draw and confirm the pond boundary' using errcode='22023'; end if;
 perform public.edit_pond_details(p_pond_id,p_name,p_area,p_area_unit,p_depth,p_depth_unit,p_location_text);
 update public.ponds set map_boundary_geojson=p_map_boundary where id=p_pond_id;
 if not found then raise exception 'Pond boundary was not saved' using errcode='42501'; end if;
 return p_pond_id;
end $$;
revoke all on function public.edit_pond_details_with_boundary_location(uuid,text,numeric,text,numeric,text,text,jsonb) from public,anon;
grant execute on function public.edit_pond_details_with_boundary_location(uuid,text,numeric,text,numeric,text,text,jsonb) to authenticated;

create or replace function public.audit_pond_boundary_location() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.map_boundary_geojson is not null and (tg_op='INSERT' or
    new.map_boundary_geojson is distinct from old.map_boundary_geojson) then
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
  values(auth.uid(),'POND_BOUNDARY_LOCATION_UPDATED','pond',new.id,
   case when tg_op='UPDATE' then jsonb_build_object('map_boundary_geojson',old.map_boundary_geojson) else null end,
   jsonb_build_object('map_boundary_geojson',new.map_boundary_geojson));
 end if;
 return new;
end $$;
revoke all on function public.audit_pond_boundary_location() from public,anon,authenticated;
drop trigger if exists pond_location_boundary_audit on public.ponds;
create trigger pond_location_boundary_audit after insert or update on public.ponds
 for each row execute function public.audit_pond_boundary_location();
notify pgrst,'reload schema';
commit;
