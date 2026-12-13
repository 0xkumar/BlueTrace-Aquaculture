-- Reference price changes must affect Pond Insights without rewriting a
-- biological metric snapshot or requiring another feed/count entry.
begin;

create or replace function public.get_live_pond_stock_value(p_pond uuid)
returns numeric language plpgsql stable security definer set search_path='' as $$
declare
  v_pond public.ponds;
  v_crop public.pond_crop_cycles;
  v_metric public.pond_metric_snapshots;
  v_count public.count_samples;
  v_timezone text;
  v_today date;
  v_price_day date;
  v_start date;
  v_species public.species;
  v_max_count_age integer;
  v_anchor numeric;
  v_price numeric;
  v_lower numeric;
  v_upper numeric;
  v_lower_price numeric;
  v_upper_price numeric;
  v_extra numeric;
  v_deduction numeric:=0;
begin
  if not public.can_view_pond_financials(p_pond) and not public.is_platform_admin() then
    raise exception 'Financial access not granted' using errcode='42501';
  end if;
  select * into v_pond from public.ponds where id=p_pond;
  if not found then return null; end if;
  if v_pond.status<>'ACTIVE' then return 0; end if;
  if v_pond.stocking_date is null then return null; end if;
  select * into v_crop from public.pond_crop_cycles
    where pond_id=p_pond order by stocking_date desc limit 1;
  if v_crop.closed_at is not null then return 0; end if;
  v_start:=coalesce(v_crop.stocking_date,v_pond.stocking_date);
  v_species:=coalesce(v_crop.species,v_pond.species);
  if v_start<>v_pond.stocking_date or v_species<>v_pond.species then return null; end if;
  select timezone into v_timezone from public.farms where id=v_pond.farm_id;
  v_today:=(now() at time zone coalesce(v_timezone,'Asia/Kolkata'))::date;
  if v_today-coalesce(v_pond.culture_origin_date,v_start)+1<15 then return null; end if;
  -- Today Prices is published on the India date, independently of DB timezone.
  v_price_day:=(now() at time zone 'Asia/Kolkata')::date;

  -- Inspect the latest snapshot, even when it is a waiting/unavailable state.
  -- Never fall back to an older valid estimate from a previous crop.
  select * into v_metric from public.pond_metric_snapshots
    where pond_id=p_pond order by calculated_at desc,id desc limit 1;
  if not found or v_metric.estimated_biomass_kg is null
    or not (v_metric.estimated_biomass_kg>0 and v_metric.estimated_biomass_kg<'Infinity'::numeric)
    or v_metric.calculated_at < (v_start::timestamp at time zone coalesce(v_timezone,'Asia/Kolkata')) then
    return null;
  end if;
  select * into v_count from public.count_samples
    where id=v_metric.latest_count_sample_id and pond_id=p_pond
      and sample_date>=v_start and sample_date<=v_today;
  if not found or not (v_count.count_value>0 and v_count.count_value<'Infinity'::numeric) then return null; end if;
  select max_count_age_days into v_max_count_age from public.platform_settings where id=true;
  if v_today-coalesce(v_pond.culture_origin_date,v_start)+1>=45
    and v_today-v_count.sample_date>coalesce(v_max_count_age,8) then return null; end if;

  -- Below 100: exact published rates; otherwise Rs 5 per extra count
  -- above the lower anchor for a maximum of three counts. Switch earlier
  -- when the reduced rate reaches the upper rate. At +4 use the upper rate.
  -- Above 100/below 160 still uses Rs 1/count; 160+ uses the 200-count rate.
  if v_count.count_value<=100 then
    select count_value into v_anchor from public.reference_shrimp_prices
      where species=v_species and price_date<=v_price_day
        and count_value=v_count.count_value
        and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
      limit 1;
    if v_anchor is null then
      select max(count_value) into v_lower from public.reference_shrimp_prices
        where species=v_species and price_date<=v_price_day
          and count_value>0 and count_value<v_count.count_value
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric;
      select min(count_value) into v_upper from public.reference_shrimp_prices
        where species=v_species and price_date<=v_price_day
          and count_value>v_count.count_value and count_value<=100
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric;
      if v_lower is null or v_upper is null then return null; end if;
      select price_per_kg into v_lower_price from public.reference_shrimp_prices
        where species=v_species and count_value=v_lower and price_date<=v_price_day
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
        order by price_date desc,created_at desc,id desc limit 1;
      select price_per_kg into v_upper_price from public.reference_shrimp_prices
        where species=v_species and count_value=v_upper and price_date<=v_price_day
          and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
        order by price_date desc,created_at desc,id desc limit 1;
      v_extra:=v_count.count_value-v_lower;
      if v_extra<=3 and round(v_lower_price-5*v_extra,2)>v_upper_price then
        v_anchor:=v_lower;
        v_deduction:=5*v_extra;
      else v_anchor:=v_upper;
      end if;
    end if;
  elsif v_count.count_value<160 then
    v_anchor:=100;
    v_deduction:=v_count.count_value-100;
  else v_anchor:=200;
  end if;
  if v_anchor is null then return null; end if;
  select price_per_kg into v_price from public.reference_shrimp_prices
    where species=v_species and count_value=v_anchor and price_date<=v_price_day
      and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
    order by price_date desc,created_at desc,id desc limit 1;
  if not found then return null; end if;
  v_price:=round(v_price-v_deduction,2);
  if v_price<0 then return null; end if;
  return round(v_metric.estimated_biomass_kg*v_price,2);
end $$;

revoke all on function public.get_live_pond_stock_value(uuid) from public,anon;
grant execute on function public.get_live_pond_stock_value(uuid) to authenticated;

-- Preserve expense calculations and the existing financial permission checks.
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
    public.get_live_pond_stock_value(p_pond)
  from physical cross join inbound cross join outbound
  ;
end $$;

revoke all on function public.get_pond_financials(uuid) from public,anon;
grant execute on function public.get_pond_financials(uuid) to authenticated;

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
  )
  select
    (physical.feed_amount + inbound.feed_amount - outbound.feed_amount)::numeric,
    (physical.application_amount + inbound.application_amount - outbound.application_amount)::numeric,
    (expenses.other_amount + inbound.other_amount - outbound.other_amount)::numeric,
    (physical.feed_amount + physical.application_amount + expenses.other_amount +
      inbound.feed_amount + inbound.application_amount + inbound.other_amount -
      outbound.feed_amount - outbound.application_amount - outbound.other_amount)::numeric,
    public.get_live_pond_stock_value(p_pond),
    (expenses.transport_amount + inbound.transport_amount - outbound.transport_amount)::numeric
  from physical cross join expenses cross join inbound cross join outbound
    ;
end $$;
revoke all on function public.get_pond_cycle_financials(uuid) from public, anon, authenticated;
grant execute on function public.get_pond_cycle_financials(uuid) to authenticated;

notify pgrst,'reload schema';
commit;
