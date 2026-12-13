-- A pond is persistent. Each start creates a distinct crop under that pond.
begin;
alter table public.ponds add column if not exists batch_month date;
alter table public.pond_crop_cycles
  add column if not exists batch_month date,
  add column if not exists check_tray_count integer,
  add column if not exists hatchery_name text;
create index if not exists pond_crop_batch_month
  on public.pond_crop_cycles(batch_month, pond_id);

create or replace function public.create_pond_cycle(
  p_pond_id uuid, p_request_id uuid, p_total_seed bigint,
  p_stocking_date date, p_batch_month date, p_check_trays integer,
  p_hatchery text, p_species public.species
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_pond public.ponds;
  v_crop public.pond_crop_cycles;
  v_stock public.pond_seed_stockings;
  v_today date;
  v_last_closed date;
begin
  if not public.has_app_data_access() then
    raise exception 'Active farm access required' using errcode = '42501';
  end if;
  select * into v_pond from public.ponds where id = p_pond_id for update;
  if not found or not exists (
    select 1 from public.farms f where f.id = v_pond.farm_id
      and f.owner_user_id = auth.uid() and f.archived_at is null
  ) then
    raise exception 'Only the farm owner can start this cycle' using errcode = '42501';
  end if;
  select (now() at time zone f.timezone)::date into v_today
    from public.farms f where f.id = v_pond.farm_id;
  if p_request_id is null or p_total_seed is null or p_total_seed < 1 or
     p_total_seed > 1000000000 or p_stocking_date is null or
     p_stocking_date < '2015-01-01' or p_stocking_date > v_today or
     p_batch_month is null or extract(day from p_batch_month) <> 1 or
     p_batch_month < '2015-01-01' or
     extract(year from p_batch_month) > extract(year from v_today) + 1 or
     p_check_trays is null or p_check_trays not between 1 and 5 or
     nullif(btrim(p_hatchery), '') is null or length(btrim(p_hatchery)) > 120 or
     p_species is null then
    raise exception 'Complete all cycle details with valid values' using errcode = '22023';
  end if;
  -- Retry identity belongs to the crop, allowing later crops in the same pond.
  select * into v_crop from public.pond_crop_cycles where id = p_request_id;
  if found then
    select * into v_stock from public.pond_seed_stockings
      where crop_id = v_crop.id and request_key = p_request_id;
    if v_crop.pond_id <> p_pond_id or v_crop.species <> p_species or
       v_crop.stocking_date <> p_stocking_date or
       v_crop.batch_month is distinct from p_batch_month or
       v_crop.check_tray_count is distinct from p_check_trays or
       v_crop.hatchery_name is distinct from btrim(p_hatchery) or
       v_stock.id is null or v_stock.purchased_pl <> p_total_seed or
       v_stock.entered_by <> auth.uid() then
      raise exception 'Request already used with different details' using errcode = '22023';
    end if;
    return v_crop.id;
  end if;
  if exists (select 1 from public.pond_crop_cycles
      where pond_id = p_pond_id and closed_at is null) or
     (v_pond.status = 'ACTIVE' and v_pond.stocking_date is not null
       and v_pond.total_stocked_pl > 0) then
    raise exception 'This pond already has a running cycle' using errcode = '22023';
  end if;
  select max((c.closed_at at time zone f.timezone)::date) into v_last_closed
    from public.pond_crop_cycles c join public.farms f on f.id = v_pond.farm_id
    where c.pond_id = p_pond_id;
  if v_last_closed is not null and p_stocking_date <= v_last_closed then
    raise exception 'Stocking date must be after the previous cycle closed' using errcode = '22023';
  end if;
  -- Old records stay intact. Only the pond's current-cycle summary changes.
  update public.ponds set status = 'ACTIVE', closed_at = null,
    stocking_date = null, purchased_pl = 0, bonus_pl = 0,
    culture_origin_date = null, nursery_effective_date = null,
    species = p_species, planned_total_seed = p_total_seed,
    planned_stocking_date = p_stocking_date, check_tray_count = p_check_trays,
    hatchery_name = btrim(p_hatchery), batch_month = p_batch_month
    where id = p_pond_id;
  insert into public.pond_crop_cycles(
    id, pond_id, species, stocking_date, batch_month, check_tray_count, hatchery_name
  ) values (
    p_request_id, p_pond_id, p_species, p_stocking_date,
    p_batch_month, p_check_trays, btrim(p_hatchery)
  );
  perform public.record_pond_stocking(p_pond_id, null, btrim(p_hatchery),
    p_species, p_total_seed, 0, p_stocking_date, p_request_id);
  -- Hide stale metrics from the previous crop until fresh measurements exist.
  insert into public.pond_metric_snapshots(pond_id, calculated_at, calculation_payload_json)
    values(p_pond_id, clock_timestamp(), jsonb_build_object(
      'method', 'NEW_CYCLE', 'crop_id', p_request_id));
  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, after_json)
    values(auth.uid(), 'CYCLE_STARTED', 'pond_crop_cycle', p_request_id,
      jsonb_build_object('pond_id', p_pond_id, 'batch_month', p_batch_month));
  return p_request_id;
end $$;
revoke all on function public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species)
  from public, anon, authenticated;
grant execute on function public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species)
  to authenticated;

-- Biomass must use measurements from the current crop only.
create or replace function public.refresh_feed_derived_biomass(p_pond uuid)
returns void
language plpgsql
security definer
set search_path=public
as $$
declare
  v_pond public.ponds;
  v_count public.count_samples;
  v_rule public.feed_rules;
  v_doc integer;
  v_today date;
  v_count_age integer;
  v_max_count_age integer;
  v_feed_days integer;
  v_valid_days integer;
  v_average_feed numeric;
  v_biomass numeric;
  v_population bigint;
  v_survival numeric;
begin
  select * into v_pond from public.ponds where id=p_pond and status='ACTIVE';
  if not found or v_pond.stocking_date is null then return; end if;

  select (now() at time zone timezone)::date into v_today from public.farms where id=v_pond.farm_id;
  v_doc := v_today-coalesce(v_pond.culture_origin_date,v_pond.stocking_date)+1;
  if v_doc < 15 then return; end if;

  select max_count_age_days,feed_average_days
  into v_max_count_age,v_feed_days
  from public.platform_settings where id=true;

  with daily as (
    select feed_date,sum(quantity_kg)::numeric total_kg
    from public.pond_feed_entries
    where pond_id=p_pond and feed_date>=v_pond.stocking_date and feed_date<=v_today
    group by feed_date
    having sum(quantity_kg)>0
    order by feed_date desc
    limit coalesce(v_feed_days,3)
  )
  select count(*)::integer,avg(total_kg)::numeric
  into v_valid_days,v_average_feed
  from daily;
  if coalesce(v_valid_days,0)=0 or coalesce(v_average_feed,0)<=0 then
    insert into public.pond_metric_snapshots(pond_id,calculated_at,calculation_payload_json)
      values(p_pond,clock_timestamp(),jsonb_build_object('method','WAITING_FOR_FEED','doc',v_doc));
    return;
  end if;

  select * into v_count
  from public.count_samples
  where pond_id=p_pond and sample_date>=v_pond.stocking_date
  order by sample_date desc,created_at desc
  limit 1;
  if not found then
    insert into public.pond_metric_snapshots(
      pond_id,calculated_at,feed_window_days,average_daily_feed_kg,
      calculation_payload_json
    ) values (
      p_pond,clock_timestamp(),v_valid_days,v_average_feed,
      jsonb_build_object('method','WAITING_FOR_SIZE','doc',v_doc,'species',v_pond.species)
    );
    return;
  end if;

  v_count_age := v_today-v_count.sample_date;
  if v_doc >= 45 and v_count_age > coalesce(v_max_count_age,8) then
    insert into public.pond_metric_snapshots(
      pond_id,calculated_at,latest_count_sample_id,feed_window_days,
      average_daily_feed_kg,calculation_payload_json
    ) values (
      p_pond,clock_timestamp(),v_count.id,v_valid_days,v_average_feed,
      jsonb_build_object(
        'method','WAITING_FOR_CURRENT_SIZE','doc',v_doc,
        'average_body_weight_g',v_count.average_body_weight_g,
        'count_value',v_count.count_value,'count_age_days',v_count_age,
        'species',v_pond.species
      )
    );
    return;
  end if;

  select * into v_rule
  from public.feed_rules
  where species=v_pond.species
    and active=true
    and effective_from<=now()
    and (effective_to is null or effective_to>now())
    and v_count.average_body_weight_g>=min_abw_g
    and v_count.average_body_weight_g<max_abw_g
  order by version desc,effective_from desc
  limit 1;
  if not found then
    insert into public.pond_metric_snapshots(
      pond_id,calculated_at,latest_count_sample_id,feed_window_days,
      average_daily_feed_kg,calculation_payload_json
    ) values (
      p_pond,clock_timestamp(),v_count.id,v_valid_days,v_average_feed,
      jsonb_build_object(
        'method','WAITING_FOR_RULE','doc',v_doc,
        'average_body_weight_g',v_count.average_body_weight_g,
        'count_value',v_count.count_value,'count_age_days',v_count_age,
        'species',v_pond.species
      )
    );
    return;
  end if;

  v_biomass := v_average_feed/(v_rule.feed_percent/100.0);
  v_population := round(v_biomass*1000.0/v_count.average_body_weight_g);
  v_survival := case
    when v_pond.total_stocked_pl>0
      then least(100.0,v_population*100.0/v_pond.total_stocked_pl)
    else null
  end;

  insert into public.pond_metric_snapshots(
    pond_id,calculated_at,latest_count_sample_id,feed_window_days,
    average_daily_feed_kg,estimated_biomass_kg,estimated_population,
    estimated_survival_percent,rule_version,calculation_payload_json
  ) values (
    p_pond,clock_timestamp(),v_count.id,v_valid_days,v_average_feed,v_biomass,v_population,
    v_survival,v_rule.version,
    jsonb_build_object(
      'method','FEED_DERIVED',
      'doc',v_doc,
      'average_body_weight_g',v_count.average_body_weight_g,
      'count_value',v_count.count_value,
      'count_age_days',v_count_age,
      'feed_percent',v_rule.feed_percent,
      'species',v_pond.species,
      'rule_id',v_rule.id
    )
  );
end $$;

-- Lifetime history remains available through get_pond_financials. Current
-- economics use only the latest crop, so a restart does not inherit old costs.
create or replace function public.get_pond_cycle_financials(p_pond uuid)
returns table(
  feed_cost numeric, application_cost numeric, other_expenses numeric,
  total_expenditure numeric, estimated_stock_value numeric,
  transportation_cost numeric
) language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.can_view_pond_financials(p_pond) and not public.is_platform_admin() then
    raise exception 'Financial access not granted' using errcode = '42501';
  end if;
  return query
  with crop as (
    select c.*, f.timezone from public.pond_crop_cycles c
      join public.ponds p on p.id = c.pond_id
      join public.farms f on f.id = p.farm_id
      where c.pond_id = p_pond order by c.stocking_date desc limit 1
  ), physical as (
    select
      (select coalesce(sum(f.cost_snapshot), 0) from public.pond_feed_entries f
        where f.pond_id = p_pond and f.feed_date >= (select stocking_date from crop)
        and f.feed_date <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)) feed_amount,
      (select coalesce(sum(a.amount), 0) from public.pond_application_entries a
        where a.pond_id = p_pond and coalesce(a.treatment_date,
          (a.application_date at time zone (select timezone from crop))::date) >= (select stocking_date from crop)
        and coalesce(a.treatment_date, (a.application_date at time zone (select timezone from crop))::date)
          <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)) application_amount
  ), expenses as (
    select coalesce(sum(e.amount), 0) other_amount,
      coalesce(sum(e.amount) filter (where lower(e.category) like '%transport%'), 0) transport_amount
    from public.manual_expenses e where e.pond_id = p_pond and (
      not exists (select 1 from crop) or
      (e.expense_date <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)
        and (e.expense_date >= (select stocking_date from crop) or
          not exists (select 1 from public.pond_crop_cycles old
            where old.pond_id = p_pond and old.stocking_date < (select stocking_date from crop))))
    )
  ), inbound as (
    select coalesce(sum(a.feed_cost_rupees), 0) feed_amount,
      coalesce(sum(a.application_cost_rupees), 0) application_amount,
      coalesce(sum(a.pl_cost_rupees + a.transport_cost_rupees + a.other_cost_rupees), 0) other_amount,
      coalesce(sum(a.transport_cost_rupees), 0) transport_amount
    from public.pond_nursery_transfer_allocations a
      where a.destination_crop_id = (select id from crop)
  ), outbound as (
    select coalesce(sum(a.feed_cost_rupees), 0) feed_amount,
      coalesce(sum(a.application_cost_rupees), 0) application_amount,
      coalesce(sum(a.pl_cost_rupees + a.transport_cost_rupees + a.other_cost_rupees), 0) other_amount,
      coalesce(sum(a.transport_cost_rupees), 0) transport_amount
    from public.pond_nursery_transfer_allocations a
      where a.source_crop_id = (select id from crop)
  ), latest_metric as (
    select m.estimated_stock_value from public.pond_metric_snapshots m
      where m.pond_id = p_pond order by m.calculated_at desc limit 1
  )
  select
    (physical.feed_amount + inbound.feed_amount - outbound.feed_amount)::numeric,
    (physical.application_amount + inbound.application_amount - outbound.application_amount)::numeric,
    (expenses.other_amount + inbound.other_amount - outbound.other_amount)::numeric,
    (physical.feed_amount + physical.application_amount + expenses.other_amount +
      inbound.feed_amount + inbound.application_amount + inbound.other_amount -
      outbound.feed_amount - outbound.application_amount - outbound.other_amount)::numeric,
    coalesce(latest_metric.estimated_stock_value, 0)::numeric,
    (expenses.transport_amount + inbound.transport_amount - outbound.transport_amount)::numeric
  from physical cross join expenses cross join inbound cross join outbound
    left join latest_metric on true;
end $$;
revoke all on function public.get_pond_cycle_financials(uuid) from public, anon, authenticated;
grant execute on function public.get_pond_cycle_financials(uuid) to authenticated;

-- Reused source ponds must allocate only the current crop during a nursery shift.
create or replace function public.preview_nursery_shift(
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
      expense_date >= v_source.stocking_date or not exists (
        select 1 from public.pond_crop_cycles old
          where old.pond_id = v_source.id and old.stocking_date < v_source.stocking_date
      )
    ) and (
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
      coalesce(treatment_date, (application_date at time zone v_timezone)::date) >= v_source.stocking_date and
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

notify pgrst, 'reload schema';
commit;
