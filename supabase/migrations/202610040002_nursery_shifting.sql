-- Nursery shifting moves an existing crop, never creates a second PL purchase.
-- The physical arrival date and biological culture origin are distinct.
alter table public.ponds
  add column culture_origin_date date,
  add column nursery_effective_date date,
  add column location_text text,
  add constraint pond_nursery_dates_check check (
    culture_origin_date is null or
    (stocking_date is not null and culture_origin_date <= stocking_date and
     nursery_effective_date = stocking_date + 1)
  ),
  add constraint pond_location_text_check check (
    location_text is null or char_length(btrim(location_text)) between 1 and 160
  );

alter table public.pond_crop_cycles
  add column culture_origin_date date,
  add column effective_start_date date,
  add constraint crop_nursery_dates_check check (
    culture_origin_date is null or
    (culture_origin_date <= stocking_date and
     effective_start_date = stocking_date + 1)
  );

alter table public.pond_seed_stockings
  drop constraint pond_seed_stockings_source_kind_check,
  add constraint pond_seed_stockings_source_kind_check
    check (source_kind in ('PARTNER','EXTERNAL','LEGACY','TRANSFER')),
  add column source_transfer_id uuid;

create table public.pond_nursery_transfers (
  id uuid primary key,
  source_pond_id uuid not null references public.ponds(id),
  source_crop_id uuid not null references public.pond_crop_cycles(id),
  destination_pond_id uuid not null references public.ponds(id),
  destination_crop_id uuid not null references public.pond_crop_cycles(id),
  previous_destination_pond_id uuid references public.ponds(id),
  shift_date date not null,
  pl_shifted bigint not null check (pl_shifted between 1 and 1000000000),
  source_original_stocked_pl bigint not null check (source_original_stocked_pl > 0),
  source_remaining_pl_before bigint not null check (source_remaining_pl_before > pl_shifted),
  share_percent numeric(10,6) not null check (share_percent > 0 and share_percent < 100),
  inherited_feed_kg numeric(14,3) not null check (inherited_feed_kg >= 0),
  source_name_snapshot text not null,
  destination_name_snapshot text not null,
  request_new_pond jsonb,
  entered_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  check (source_pond_id <> destination_pond_id),
  check ((previous_destination_pond_id is null) = (request_new_pond is not null))
);
create index pond_nursery_source_crop_idx
  on public.pond_nursery_transfers(source_crop_id, shift_date, created_at);
create index pond_nursery_destination_crop_idx
  on public.pond_nursery_transfers(destination_crop_id, shift_date);
create index pond_nursery_source_pond_idx
  on public.pond_nursery_transfers(source_pond_id, shift_date);
create index pond_nursery_destination_pond_idx
  on public.pond_nursery_transfers(destination_pond_id, shift_date);

alter table public.pond_seed_stockings
  add constraint pond_seed_stockings_source_transfer_fk
    foreign key (source_transfer_id) references public.pond_nursery_transfers(id),
  add constraint pond_seed_stockings_transfer_provenance_check
    check ((source_kind = 'TRANSFER') = (source_transfer_id is not null));
create unique index one_stocking_per_nursery_transfer
  on public.pond_seed_stockings(source_transfer_id)
  where source_transfer_id is not null;

-- Financial shares are separate so ordinary pond members can see transferred
-- stock/feed without acquiring feed prices or setup cost information.
create table public.pond_nursery_transfer_allocations (
  transfer_id uuid primary key references public.pond_nursery_transfers(id),
  source_pond_id uuid not null references public.ponds(id),
  source_crop_id uuid not null references public.pond_crop_cycles(id),
  destination_pond_id uuid not null references public.ponds(id),
  destination_crop_id uuid not null references public.pond_crop_cycles(id),
  feed_cost_rupees numeric(16,2) not null check (feed_cost_rupees >= 0),
  pl_cost_rupees numeric(16,2) not null check (pl_cost_rupees >= 0),
  transport_cost_rupees numeric(16,2) not null check (transport_cost_rupees >= 0),
  application_cost_rupees numeric(16,2) not null check (application_cost_rupees >= 0),
  other_cost_rupees numeric(16,2) not null check (other_cost_rupees >= 0)
);
create index nursery_alloc_source_pond_idx
  on public.pond_nursery_transfer_allocations(source_pond_id);
create index nursery_alloc_destination_pond_idx
  on public.pond_nursery_transfer_allocations(destination_pond_id);

alter table public.pond_nursery_transfers enable row level security;
alter table public.pond_nursery_transfer_allocations enable row level security;
revoke all on public.pond_nursery_transfers,
  public.pond_nursery_transfer_allocations from anon, authenticated;
grant select on public.pond_nursery_transfers,
  public.pond_nursery_transfer_allocations to authenticated;
create policy nursery_transfer_read on public.pond_nursery_transfers
  for select to authenticated using (
    public.can_access_pond(source_pond_id) or
    public.can_access_pond(destination_pond_id) or public.is_platform_admin()
  );
create policy nursery_allocation_read on public.pond_nursery_transfer_allocations
  for select to authenticated using (
    public.can_view_pond_financials(source_pond_id) or
    public.can_view_pond_financials(destination_pond_id) or
    public.is_platform_admin()
  );

-- The preview and save use identical source balances. Later transfers always
-- use the original stock denominator, as chosen by the farmer.
create function public.preview_nursery_shift(
  p_source_pond_id uuid,
  p_destination_pond_id uuid,
  p_shifted_pl bigint,
  p_shift_date date
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_source public.ponds;
  v_target public.ponds;
  v_crop public.pond_crop_cycles;
  v_original bigint;
  v_remaining bigint;
  v_today date;
  v_timezone text;
  v_origin date;
  v_ratio numeric;
  v_feed_kg numeric := 0;
  v_feed_cost numeric := 0;
  v_pl_cost numeric := 0;
  v_transport_cost numeric := 0;
  v_application_cost numeric := 0;
  v_other_cost numeric := 0;
begin
  if not public.has_app_data_access() then
    raise exception 'Active farm access required' using errcode = '42501';
  end if;
  select * into v_source from public.ponds where id = p_source_pond_id;
  if not found or not exists (
    select 1 from public.farms f where f.id = v_source.farm_id
      and f.owner_user_id = auth.uid() and f.archived_at is null
  ) then
    raise exception 'Only the farm owner can shift this crop'
      using errcode = '42501';
  end if;
  if v_source.status <> 'ACTIVE' or v_source.stocking_date is null then
    raise exception 'Choose a stocked, active source pond'
      using errcode = '22023';
  end if;
  select * into v_crop from public.pond_crop_cycles
    where pond_id = v_source.id and closed_at is null;
  if not found then
    raise exception 'Source pond has no active crop' using errcode = '22023';
  end if;
  select f.timezone, (now() at time zone f.timezone)::date
    into v_timezone, v_today from public.farms f where f.id = v_source.farm_id;
  if p_shift_date is null or p_shift_date < coalesce(
      v_source.nursery_effective_date, v_source.stocking_date
    ) or p_shift_date > v_today then
    raise exception 'Choose a shifting date during the active source crop'
      using errcode = '22023';
  end if;
  if p_destination_pond_id is not null then
    select * into v_target from public.ponds where id = p_destination_pond_id;
    if not found or v_target.id = v_source.id or
       v_target.farm_id <> v_source.farm_id then
      raise exception 'Choose another pond in the same farm'
        using errcode = '22023';
    end if;
    if v_target.status = 'CLOSED' and v_target.closed_at is not null and
       p_shift_date < (v_target.closed_at at time zone v_timezone)::date then
      raise exception 'Shifting date must be on or after the destination was closed'
        using errcode = '22023';
    end if;
  end if;

  select source_original_stocked_pl into v_original
    from public.pond_nursery_transfers
    where source_crop_id = v_crop.id
    order by created_at, id limit 1;
  v_original := coalesce(v_original, v_source.total_stocked_pl);
  select v_original - coalesce(sum(pl_shifted), 0) into v_remaining
    from public.pond_nursery_transfers where source_crop_id = v_crop.id;
  if p_shifted_pl is null or p_shifted_pl < 1 or
     p_shifted_pl >= v_remaining then
    raise exception 'Shift fewer than the % shrimp remaining in the source pond',
      greatest(v_remaining, 0) using errcode = '22023';
  end if;
  v_ratio := p_shifted_pl::numeric / v_original;
  v_origin := coalesce(v_source.culture_origin_date, v_source.stocking_date);

  -- These are actual source records through the end of the shifting day.
  select coalesce(sum(quantity_kg), 0), coalesce(sum(cost_snapshot), 0)
    into v_feed_kg, v_feed_cost
    from public.pond_feed_entries
    where pond_id = v_source.id and feed_date <= p_shift_date
      and feed_date >= coalesce(v_source.nursery_effective_date,
                               v_source.stocking_date);
  select v_feed_kg + coalesce(sum(t.inherited_feed_kg), 0)
    into v_feed_kg from public.pond_nursery_transfers t
    where t.destination_crop_id = v_crop.id;
  select v_feed_cost + coalesce(sum(a.feed_cost_rupees), 0),
         v_pl_cost + coalesce(sum(a.pl_cost_rupees), 0),
         v_transport_cost + coalesce(sum(a.transport_cost_rupees), 0),
         v_application_cost + coalesce(sum(a.application_cost_rupees), 0),
         v_other_cost + coalesce(sum(a.other_cost_rupees), 0)
    into v_feed_cost, v_pl_cost, v_transport_cost,
         v_application_cost, v_other_cost
    from public.pond_nursery_transfer_allocations a
    where a.destination_crop_id = v_crop.id;

  select v_pl_cost + coalesce(sum(amount) filter (
           where lower(category) like '%pl purchase%' or
                 lower(category) like '%seed%'), 0),
         v_transport_cost + coalesce(sum(amount) filter (
           where lower(category) like '%transport%'), 0),
         v_other_cost + coalesce(sum(amount) filter (
           where lower(category) not like '%pl purchase%' and
                 lower(category) not like '%seed%' and
                 lower(category) not like '%transport%'), 0)
    into v_pl_cost, v_transport_cost, v_other_cost
    from public.manual_expenses
    where pond_id = v_source.id and (
      expense_date <= p_shift_date or description in (
        'Total PL price entered during pond creation',
        'Transportation and other expenses entered during pond creation',
        'Total PL price for pond setup',
        'Transportation and other expenses for pond setup'
      )
    );
  select v_application_cost + coalesce(sum(amount), 0)
    into v_application_cost
    from public.pond_application_entries
    where pond_id = v_source.id and
      coalesce(treatment_date,
        (application_date at time zone v_timezone)::date) <= p_shift_date;

  return jsonb_build_object(
    'share_percent', round(v_ratio * 100, 6),
    'source_original_stocked_pl', v_original,
    'source_remaining_pl_before', v_remaining,
    'source_remaining_pl_after', v_remaining - p_shifted_pl,
    'inherited_feed_kg', round(v_feed_kg * v_ratio, 3),
    'inherited_feed_cost_rupees', round(v_feed_cost * v_ratio, 2),
    'inherited_pl_cost_rupees', round(v_pl_cost * v_ratio, 2),
    'inherited_transport_cost_rupees', round(v_transport_cost * v_ratio, 2),
    'inherited_application_cost_rupees',
      round(v_application_cost * v_ratio, 2),
    'inherited_other_cost_rupees', round(v_other_cost * v_ratio, 2),
    'doc_on_shift_date', p_shift_date - v_origin + 1,
    'doc_next_day', p_shift_date - v_origin + 2,
    'destination_needs_close',
      p_destination_pond_id is not null and
      not (v_target.status = 'CLOSED' or
        (v_target.status = 'ACTIVE' and
         v_target.total_stocked_pl = 0 and not exists (
           select 1 from public.pond_crop_cycles c
           where c.pond_id = v_target.id and c.closed_at is null
         )))
  );
end $$;

revoke all on function public.preview_nursery_shift(uuid,uuid,bigint,date)
  from public, anon;
grant execute on function public.preview_nursery_shift(uuid,uuid,bigint,date)
  to authenticated;

create function public.shift_nursery_crop(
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
  v_archive_name text;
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
    if v_target.boundary_geojson is null or
       v_target.check_tray_count not between 1 and 100 then
      raise exception 'Map the destination pond and set its check trays first'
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
    v_trays := v_target.check_tray_count;
    v_boundary := v_target.boundary_geojson;
    v_location := v_target.location_text;
    v_archive_name := v_target.name || ' (closed ' ||
      left(v_target.id::text, 8) || ')';
    update public.ponds set name = v_archive_name where id = v_target.id;
  end if;

  -- Insert unstocked so the legacy initial-stock trigger does not invent a
  -- hatchery purchase. This transaction creates explicit TRANSFER provenance.
  insert into public.ponds(
    farm_id, name, species, stocking_date, culture_origin_date,
    nursery_effective_date, location_text, purchased_pl, bonus_pl,
    initial_survival_percent, check_tray_count, planned_total_seed,
    planned_stocking_date, boundary_geojson, created_by
  ) values (
    v_source.farm_id, v_name, v_source.species, p_shift_date, v_origin,
    p_shift_date + 1, v_location, 0, 0, 100, v_trays, p_shifted_pl,
    p_shift_date, v_boundary, auth.uid()
  ) returning id into v_destination_pond_id;
  insert into public.pond_crop_cycles(
    pond_id, species, stocking_date, culture_origin_date,
    effective_start_date
  ) values (
    v_destination_pond_id, v_source.species, p_shift_date, v_origin,
    p_shift_date + 1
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

revoke all on function public.shift_nursery_crop(
  uuid,uuid,uuid,jsonb,bigint,date
) from public, anon;
grant execute on function public.shift_nursery_crop(
  uuid,uuid,uuid,jsonb,bigint,date
) to authenticated;

-- Preserve physical feed and expenses. Financial totals move through signed
-- allocations, so farm-wide sums remain unchanged after a transfer.
create or replace function public.get_pond_financials(p_pond uuid)
returns table(
  feed_cost numeric, application_cost numeric, other_expenses numeric,
  total_expenditure numeric, estimated_stock_value numeric
) language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.can_view_pond_financials(p_pond) and
     not public.is_platform_admin() then
    raise exception 'Financial access not granted' using errcode = '42501';
  end if;
  return query
  with physical as (
    select
      (select coalesce(sum(f.cost_snapshot), 0) from public.pond_feed_entries f
        where f.pond_id = p_pond) as feed_amount,
      (select coalesce(sum(a.amount), 0) from public.pond_application_entries a
        where a.pond_id = p_pond) as application_amount,
      (select coalesce(sum(e.amount), 0) from public.manual_expenses e
        where e.pond_id = p_pond) as other_amount
  ), inbound as (
    select coalesce(sum(a.feed_cost_rupees), 0) feed_amount,
      coalesce(sum(a.application_cost_rupees), 0) application_amount,
      coalesce(sum(a.pl_cost_rupees + a.transport_cost_rupees +
                   a.other_cost_rupees), 0) other_amount
    from public.pond_nursery_transfer_allocations a
    where a.destination_pond_id = p_pond
  ), outbound as (
    select coalesce(sum(a.feed_cost_rupees), 0) feed_amount,
      coalesce(sum(a.application_cost_rupees), 0) application_amount,
      coalesce(sum(a.pl_cost_rupees + a.transport_cost_rupees +
                   a.other_cost_rupees), 0) other_amount
    from public.pond_nursery_transfer_allocations a
    where a.source_pond_id = p_pond
  ), latest_metric as (
    select m.estimated_stock_value from public.pond_metric_snapshots m
    where m.pond_id = p_pond order by m.calculated_at desc limit 1
  )
  select
    (physical.feed_amount + inbound.feed_amount - outbound.feed_amount)::numeric,
    (physical.application_amount + inbound.application_amount -
      outbound.application_amount)::numeric,
    (physical.other_amount + inbound.other_amount - outbound.other_amount)::numeric,
    (physical.feed_amount + physical.application_amount + physical.other_amount +
      inbound.feed_amount + inbound.application_amount + inbound.other_amount -
      outbound.feed_amount - outbound.application_amount -
      outbound.other_amount)::numeric,
    coalesce(latest_metric.estimated_stock_value, 0)::numeric
  from physical cross join inbound cross join outbound
  left join latest_metric on true;
end $$;

-- Existing entry RPCs and table insert paths still use stocking_date. A
-- transferred pond arrives on the shifting day but starts new daily records
-- the following day, so enforce this at the table boundary for every path.
create function public.enforce_nursery_effective_date()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_earliest date;
  v_timezone text;
  v_value text;
  v_day date;
begin
  select p.nursery_effective_date, f.timezone into v_earliest, v_timezone
    from public.ponds p join public.farms f on f.id = p.farm_id
    where p.id = new.pond_id;
  if v_earliest is null then return new; end if;
  v_value := to_jsonb(new)->>tg_argv[0];
  if v_value is null and tg_table_name = 'pond_application_entries' then
    v_value := to_jsonb(new)->>'application_date';
    v_day := (v_value::timestamptz at time zone v_timezone)::date;
  elsif v_value is null then
    return new;
  elsif tg_argv[1] = 'timestamp' then
    v_day := (v_value::timestamptz at time zone v_timezone)::date;
  else
    v_day := v_value::date;
  end if;
  if v_day < v_earliest then
    raise exception 'New records for a shifted pond start on %, at inherited DOC',
      v_earliest using errcode = '22023';
  end if;
  return new;
end $$;

create trigger nursery_feed_start before insert or update of feed_date, pond_id
  on public.pond_feed_entries for each row
  execute function public.enforce_nursery_effective_date('feed_date','date');
create trigger nursery_feed_day_start before insert or update of feed_date, pond_id
  on public.pond_feed_day_details for each row
  execute function public.enforce_nursery_effective_date('feed_date','date');
create trigger nursery_count_start before insert or update of sample_date, pond_id
  on public.count_samples for each row
  execute function public.enforce_nursery_effective_date('sample_date','date');
create trigger nursery_treatment_start before insert or update of treatment_date, pond_id
  on public.pond_application_entries for each row
  execute function public.enforce_nursery_effective_date('treatment_date','date');
create trigger nursery_tray_start before insert or update of feeding_at, pond_id
  on public.pond_tray_checks for each row
  execute function public.enforce_nursery_effective_date('feeding_at','timestamp');
create trigger nursery_water_start before insert or update of report_date, pond_id
  on public.pond_water_reports for each row
  execute function public.enforce_nursery_effective_date('report_date','date');
create trigger nursery_vibrio_start before insert or update of report_date, pond_id
  on public.pond_vibrio_reports for each row
  execute function public.enforce_nursery_effective_date('report_date','date');
create trigger nursery_harvest_start before insert or update of harvest_date, pond_id
  on public.pond_harvest_records for each row
  execute function public.enforce_nursery_effective_date('harvest_date','date');
create trigger nursery_deal_harvest_start before insert or update of harvest_date, pond_id
  on public.harvests for each row
  execute function public.enforce_nursery_effective_date('harvest_date','date');
create trigger nursery_expense_start before insert or update of expense_date, pond_id
  on public.manual_expenses for each row
  execute function public.enforce_nursery_effective_date('expense_date','date');

revoke all on function public.enforce_nursery_effective_date()
  from public, anon, authenticated;
notify pgrst, 'reload schema';
