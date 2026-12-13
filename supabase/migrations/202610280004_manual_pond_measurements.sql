-- Farmer-entered pond measurements replace map selection for new ponds.
-- Retain existing geographic data and all stock/cycle/accounting behavior.
begin;
alter table public.ponds
  alter column area type numeric,
  add column if not exists depth numeric,
  add column if not exists depth_unit text,
  add column if not exists depth_meters numeric;
alter table public.ponds drop constraint if exists pond_boundary_complete;
alter table public.ponds add constraint pond_boundary_complete check (
  (boundary_geojson is null and centroid_latitude is null and centroid_longitude is null
    and location_created_at is null and location_updated_at is null
    and (area_square_meters is null or area_square_meters between 1 and 100000000))
  or
  (boundary_geojson is not null and area_square_meters between 1 and 100000000
    and centroid_latitude between -90 and 90 and centroid_longitude between -180 and 180
    and location_created_at is not null and location_updated_at is not null)
);
comment on column public.ponds.area_square_meters is
  'Pond area in square meters, derived from entered area/unit or an existing geographic boundary.';
comment on column public.ponds.depth_meters is
  'Pond depth in meters, derived from entered depth and feet/meters unit.';
create or replace function public.validate_pond_boundary()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_values jsonb;
begin
  if new.depth is not null then
    if new.depth <= 0 or new.depth in ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)
       or new.depth_unit is null or new.depth_unit not in ('feet','meters') then
      raise exception 'Enter a valid pond depth and unit' using errcode='22023';
    end if;
    new.depth_meters := new.depth * case new.depth_unit when 'feet' then 0.3048 else 1 end;
    if new.depth_meters > 100 then
      raise exception 'Pond depth cannot exceed 100 meters' using errcode='22023';
    end if;
  elsif new.depth_unit is not null or new.depth_meters is not null then
    raise exception 'Enter a valid pond depth' using errcode='22023';
  end if;
  if new.boundary_geojson is null then
    if new.area is null then
      -- Older unmapped rows remain editable without inventing measurements.
      if tg_op = 'INSERT' then
        raise exception 'Enter the pond size and depth' using errcode='22023';
      end if;
      new.area_square_meters := null;
    else
      if new.area in ('NaN'::numeric,'Infinity'::numeric,'-Infinity'::numeric)
         or new.area_unit is null or new.area_unit not in ('acre','hectare') then
        raise exception 'Enter a valid pond size and unit' using errcode='22023';
      end if;
      new.area := trunc(new.area, 2);
      new.area_square_meters := new.area * case new.area_unit
        when 'acre' then 4046.8564224 else 10000 end;
      if new.area_square_meters not between 1 and 100000000 then
        raise exception 'Pond size must be positive and no more than 100,000,000 square meters'
          using errcode='22023';
      end if;
      if tg_op = 'INSERT' and new.depth is null then
        raise exception 'Enter the pond depth' using errcode='22023';
      end if;
    end if;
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

create or replace function public.create_pond_with_initial_costs(
  p_pond jsonb,
  p_total_pl_price numeric,
  p_transportation_other_expenses numeric
) returns uuid
language plpgsql security invoker set search_path = ''
as $$
declare
  v_pond_id uuid;
  v_expense_date date;
begin
  if p_pond is null or jsonb_typeof(p_pond) <> 'object' then
    raise exception 'Complete the pond details' using errcode = '22023';
  end if;
  if (p_total_pl_price is not null and
      (p_total_pl_price < 0 or p_total_pl_price > 999999999999.99 or
       p_total_pl_price <> round(p_total_pl_price, 2) or
       p_total_pl_price in ('NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric)))
     or (p_transportation_other_expenses is not null and
      (p_transportation_other_expenses < 0 or
       p_transportation_other_expenses > 999999999999.99 or
       p_transportation_other_expenses <> round(p_transportation_other_expenses, 2) or
       p_transportation_other_expenses in ('NaN'::numeric, 'Infinity'::numeric, '-Infinity'::numeric))) then
    raise exception 'Enter valid non-negative rupee amounts with at most two decimal places'
      using errcode = '22023';
  end if;

  v_pond_id := coalesce(nullif(p_pond->>'id', '')::uuid, gen_random_uuid());
  insert into public.ponds(
    id, farm_id, name, species, stocking_date, purchased_pl, bonus_pl,
    initial_survival_percent, boundary_geojson, created_by,
    area, area_unit, depth, depth_unit,
    check_tray_count, planned_total_seed, planned_stocking_date, hatchery_name
  ) values (
    v_pond_id,
    (p_pond->>'farm_id')::uuid,
    p_pond->>'name',
    (p_pond->>'species')::public.species,
    (p_pond->>'stocking_date')::date,
    coalesce((p_pond->>'purchased_pl')::bigint, 0),
    coalesce((p_pond->>'bonus_pl')::bigint, 0),
    coalesce((p_pond->>'initial_survival_percent')::numeric, 90),
    nullif(p_pond->'boundary_geojson', 'null'::jsonb),
    auth.uid(),
    trunc((p_pond->>'area')::numeric, 2),
    p_pond->>'area_unit',
    (p_pond->>'depth')::numeric,
    p_pond->>'depth_unit',
    coalesce((p_pond->>'check_tray_count')::integer, 0),
    (p_pond->>'planned_total_seed')::bigint,
    (p_pond->>'planned_stocking_date')::date,
    p_pond->>'hatchery_name'
  );

  select (now() at time zone f.timezone)::date into v_expense_date
    from public.ponds p join public.farms f on f.id = p.farm_id
    where p.id = v_pond_id;

  if p_total_pl_price is not null then
    insert into public.manual_expenses(
      pond_id, expense_date, category, description, amount, entered_by
    ) values (
      v_pond_id, v_expense_date, 'PL purchase',
      'Total PL price entered during pond creation', p_total_pl_price, auth.uid()
    );
  end if;
  if p_transportation_other_expenses is not null then
    insert into public.manual_expenses(
      pond_id, expense_date, category, description, amount, entered_by
    ) values (
      v_pond_id, v_expense_date, 'Transportation and other expenses',
      'Transportation and other expenses entered during pond creation',
      p_transportation_other_expenses, auth.uid()
    );
  end if;
  return v_pond_id;
end $$;

revoke all on function public.create_pond_with_initial_costs(jsonb,numeric,numeric)
  from public, anon;
grant execute on function public.create_pond_with_initial_costs(jsonb,numeric,numeric)
  to authenticated;

create or replace function public.shift_nursery_crop(
  p_request_id uuid,
  p_source_pond_id uuid,
  p_destination_pond_id uuid,
  p_new_pond jsonb,
  p_shifted_pl bigint,
  p_shift_date date
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_source public.ponds;
  v_target public.ponds;
  v_existing public.pond_nursery_transfers;
  v_source_crop public.pond_crop_cycles;
  v_destination_pond_id uuid;
  v_destination_crop_id uuid;
  v_quote jsonb;
  v_origin date;
  v_name text;
  v_trays integer;
  v_boundary jsonb;
  v_location text;
begin
  if p_request_id is null or p_source_pond_id is null then
    raise exception 'Choose a source pond and try again'
      using errcode = '22023';
  end if;
  -- The row lock serializes simultaneous transfers from the same stock. Lock
  -- both physical ponds in one stable order to avoid reciprocal deadlocks.
  perform 1 from public.ponds
    where id in (p_source_pond_id, p_destination_pond_id)
    order by id for update;
  select * into v_source from public.ponds where id = p_source_pond_id;
  if not found or not public.has_app_data_access() or not exists (
    select 1 from public.farms f where f.id = v_source.farm_id
      and f.owner_user_id = auth.uid() and f.archived_at is null
  ) then
    raise exception 'Only the farm owner can shift this crop'
      using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_id::text, 0));
  select * into v_existing from public.pond_nursery_transfers
    where id = p_request_id;
  if found then
    if v_existing.source_pond_id <> p_source_pond_id or
       v_existing.previous_destination_pond_id is distinct from
         p_destination_pond_id or
       v_existing.request_new_pond is distinct from p_new_pond or
       v_existing.pl_shifted <> p_shifted_pl or
       v_existing.shift_date <> p_shift_date or
       v_existing.entered_by <> auth.uid() then
      raise exception 'This shifting request was already used with different details'
        using errcode = '22023';
    end if;
    return v_existing.destination_pond_id;
  end if;
  if (p_destination_pond_id is null) = (p_new_pond is null) then
    raise exception 'Choose a new pond or an existing pond'
      using errcode = '22023';
  end if;

  select * into v_source_crop from public.pond_crop_cycles
    where pond_id = v_source.id and closed_at is null for update;
  v_quote := public.preview_nursery_shift(
    p_source_pond_id, p_destination_pond_id, p_shifted_pl, p_shift_date
  );
  v_origin := coalesce(v_source.culture_origin_date, v_source.stocking_date);

  if p_destination_pond_id is null then
    if jsonb_typeof(p_new_pond) is distinct from 'object' then
      raise exception 'Complete the new pond details' using errcode = '22023';
    end if;
    v_name := btrim(p_new_pond->>'name');
    v_trays := (p_new_pond->>'check_tray_count')::integer;
    v_boundary := p_new_pond->'boundary_geojson';
    v_location := nullif(btrim(p_new_pond->>'location_text'), '');
    if v_name is null or char_length(v_name) not between 1 and 120 or
       v_trays is null or v_trays not between 1 and 100 or
       v_boundary is null or
       (v_location is not null and char_length(v_location) > 160) then
      raise exception 'Enter pond name, 1–100 check trays and pond location'
        using errcode = '22023';
    end if;
    if exists (
      select 1 from public.ponds p where p.farm_id = v_source.farm_id
        and lower(btrim(p.name)) = lower(v_name)
        and p.status <> 'CLOSED'
    ) then
      raise exception 'A pond with this name already exists in this farm'
        using errcode = '23505';
    end if;
    -- This also gives a precise error for a self-intersecting or tiny map.
    perform public.calculate_pond_boundary(v_boundary);
  else
    select * into v_target from public.ponds
      where id = p_destination_pond_id;
    if not found or v_target.farm_id <> v_source.farm_id or
       v_target.id = v_source.id then
      raise exception 'Choose another pond in the same farm'
        using errcode = '22023';
    end if;
    if (v_quote->>'destination_needs_close')::boolean then
      raise exception 'Close the existing pond cycle before shifting into it'
        using errcode = '22023';
    end if;
    if v_target.area_square_meters is null then
      raise exception 'Set the destination pond size first'
        using errcode = '22023';
    end if;
    if exists (
      select 1 from public.buyer_deals d where d.pond_id = v_target.id
        and d.status in ('REQUESTED','CONFIRMED','HARVESTING',
                         'RECONCILIATION','DISPUTED')
    ) then
      raise exception 'Complete or withdraw the destination buyer deal first'
        using errcode = '22023';
    end if;
    -- A prepared pond has no crop to close. Archiving it is safe; stocked
    -- active ponds require the user to close their cycle explicitly first.
    if v_target.status = 'ACTIVE' and v_target.total_stocked_pl = 0 then
      update public.ponds set status = 'CLOSED', closed_at = now()
        where id = v_target.id;
    end if;
    v_name := v_target.name;
    v_trays := coalesce(nullif(v_target.check_tray_count, 0), v_source.check_tray_count);
    v_boundary := v_target.boundary_geojson;
    v_location := v_target.location_text;
  end if;

  -- Insert unstocked so the legacy initial-stock trigger does not invent a
  -- hatchery purchase. This transaction creates explicit TRANSFER provenance.
  insert into public.ponds(
    farm_id, name, species, stocking_date, culture_origin_date,
    nursery_effective_date, location_text, purchased_pl, bonus_pl,
    initial_survival_percent, check_tray_count, planned_total_seed,
    planned_stocking_date, boundary_geojson, created_by,
    area, area_unit, depth, depth_unit
  ) values (
    v_source.farm_id, v_name, v_source.species, p_shift_date, v_origin,
    p_shift_date, v_location, 0, 0, 100, v_trays, p_shifted_pl,
    p_shift_date, v_boundary, auth.uid(),
    v_target.area, v_target.area_unit, v_target.depth, v_target.depth_unit
  ) returning id into v_destination_pond_id;
  insert into public.pond_crop_cycles(
    pond_id, species, stocking_date, culture_origin_date,
    effective_start_date
  ) values (
    v_destination_pond_id, v_source.species, p_shift_date, v_origin,
    p_shift_date
  ) returning id into v_destination_crop_id;

  insert into public.pond_nursery_transfers(
    id, source_pond_id, source_crop_id, destination_pond_id,
    destination_crop_id, previous_destination_pond_id, shift_date,
    pl_shifted, source_original_stocked_pl, source_remaining_pl_before,
    share_percent, inherited_feed_kg, source_name_snapshot,
    destination_name_snapshot, request_new_pond, entered_by
  ) values (
    p_request_id, v_source.id, v_source_crop.id, v_destination_pond_id,
    v_destination_crop_id, p_destination_pond_id, p_shift_date,
    p_shifted_pl, (v_quote->>'source_original_stocked_pl')::bigint,
    (v_quote->>'source_remaining_pl_before')::bigint,
    (v_quote->>'share_percent')::numeric,
    (v_quote->>'inherited_feed_kg')::numeric, v_source.name, v_name,
    p_new_pond, auth.uid()
  );
  insert into public.pond_nursery_transfer_allocations(
    transfer_id, source_pond_id, source_crop_id, destination_pond_id,
    destination_crop_id, feed_cost_rupees, pl_cost_rupees,
    transport_cost_rupees, application_cost_rupees, other_cost_rupees
  ) values (
    p_request_id, v_source.id, v_source_crop.id, v_destination_pond_id,
    v_destination_crop_id,
    (v_quote->>'inherited_feed_cost_rupees')::numeric,
    (v_quote->>'inherited_pl_cost_rupees')::numeric,
    (v_quote->>'inherited_transport_cost_rupees')::numeric,
    (v_quote->>'inherited_application_cost_rupees')::numeric,
    (v_quote->>'inherited_other_cost_rupees')::numeric
  );
  insert into public.pond_seed_stockings(
    crop_id, pond_id, pond_name_snapshot, source_kind, source_transfer_id,
    supplier_name, purchased_pl, bonus_pl, stocking_date, entered_by,
    request_key
  ) values (
    v_destination_crop_id, v_destination_pond_id, v_name, 'TRANSFER',
    p_request_id, 'Transferred from ' || v_source.name, p_shifted_pl, 0,
    p_shift_date, auth.uid(), p_request_id
  );
  update public.ponds set purchased_pl = p_shifted_pl
    where id = v_destination_pond_id;

  insert into public.farm_member_pond_access(
    farm_member_id, pond_id, permission_level
  ) select a.farm_member_id, v_destination_pond_id, a.permission_level
    from public.farm_member_pond_access a
    where a.pond_id = coalesce(p_destination_pond_id, v_source.id)
    on conflict do nothing;
  insert into public.audit_logs(
    actor_user_id, action, entity_type, entity_id, after_json
  ) values (
    auth.uid(), 'NURSERY_SHIFTED', 'pond_nursery_transfer', p_request_id,
    jsonb_build_object('source_pond_id', v_source.id,
      'destination_pond_id', v_destination_pond_id,
      'shift_date', p_shift_date, 'pl_shifted', p_shifted_pl)
  );
  return v_destination_pond_id;
end $$;
notify pgrst, 'reload schema';
commit;
