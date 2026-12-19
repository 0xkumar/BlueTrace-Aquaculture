-- Optional descriptive location text is independent of a pond's map boundary.
-- Preserve existing creation signatures, accounting behavior and RLS permissions.
begin;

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
  v_location_text text;
begin
  if p_pond is null or jsonb_typeof(p_pond) <> 'object' then
    raise exception 'Complete the pond details' using errcode = '22023';
  end if;
  if p_pond ? 'location_text'
     and p_pond->'location_text' <> 'null'::jsonb
     and jsonb_typeof(p_pond->'location_text') <> 'string' then
    raise exception 'Enter a location of no more than 160 characters' using errcode = '22023';
  end if;
  v_location_text := nullif(btrim(p_pond->>'location_text'), '');
  if length(v_location_text) > 160 then
    raise exception 'Enter a location of no more than 160 characters' using errcode = '22023';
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
    check_tray_count, planned_total_seed, planned_stocking_date, hatchery_name, location_text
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
    p_pond->>'hatchery_name',
    v_location_text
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

-- A distinct RPC lets new clients detect an un-upgraded backend instead of
-- successfully creating a pond while silently discarding its location text.
create or replace function public.create_pond_with_location_text(
  p_pond jsonb,
  p_total_pl_price numeric,
  p_transportation_other_expenses numeric
) returns uuid
language plpgsql security invoker set search_path = ''
as $$
begin
  if p_pond is null or jsonb_typeof(p_pond) <> 'object'
     or jsonb_typeof(p_pond->'location_text') is distinct from 'string'
     or nullif(btrim(p_pond->>'location_text'), '') is null
     or length(btrim(p_pond->>'location_text')) > 160 then
    raise exception 'Enter a location of no more than 160 characters' using errcode = '22023';
  end if;

  -- Keep the existing creation checks and geometry behavior. All inserts,
  -- expenses and location updates run in the same database transaction.
  if p_pond->'map_boundary_geojson' is not null
     and p_pond->'map_boundary_geojson' <> 'null'::jsonb then
    return public.create_pond_with_boundary_location(
      p_pond, p_total_pl_price, p_transportation_other_expenses
    );
  elsif (p_pond->'pin_latitude' is not null and p_pond->'pin_latitude' <> 'null'::jsonb)
     or (p_pond->'pin_longitude' is not null and p_pond->'pin_longitude' <> 'null'::jsonb) then
    return public.create_pond_with_location(
      p_pond, p_total_pl_price, p_transportation_other_expenses
    );
  else
    return public.create_pond_with_initial_costs(
      p_pond, p_total_pl_price, p_transportation_other_expenses
    );
  end if;
end $$;

revoke all on function public.create_pond_with_location_text(jsonb,numeric,numeric)
  from public, anon;
grant execute on function public.create_pond_with_location_text(jsonb,numeric,numeric)
  to authenticated;

notify pgrst, 'reload schema';
commit;

select 'Create Pond optional Location is ready' as status;
