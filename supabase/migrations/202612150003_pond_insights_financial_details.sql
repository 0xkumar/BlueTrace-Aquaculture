-- Exact valuation inputs and separate PL costs for the approved Insights UI.
-- Read-only endpoints; existing totals and India pricing policy are preserved.
begin;

create or replace function public.pond_stock_valuation_details(p_pond uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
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
  v_anchor numeric;
  v_price numeric;
  v_lower numeric;
  v_upper numeric;
  v_lower_price numeric;
  v_upper_price numeric;
  v_extra numeric;
  v_deduction numeric:=0;
  v_basis jsonb:='{}'::jsonb;
begin
  if not public.can_view_pond_financials(p_pond) and not public.is_platform_admin() then
    raise exception 'Financial access not granted' using errcode='42501';
  end if;
  select * into v_pond from public.ponds where id=p_pond;
  if not found then return v_basis; end if;
  if v_pond.status<>'ACTIVE' then return jsonb_build_object('estimated_stock_value',0); end if;
  if v_pond.stocking_date is null then return v_basis; end if;
  select * into v_crop from public.pond_crop_cycles
    where pond_id=p_pond
    order by (closed_at is null) desc,stocking_date desc,cycle_number desc,created_at desc,id desc limit 1;
  if not found then return v_basis; end if;
  if v_crop.closed_at is not null then return jsonb_build_object('estimated_stock_value',0); end if;
  v_start:=v_crop.stocking_date;
  v_species:=v_crop.species;
  if v_start<>v_pond.stocking_date or v_species<>v_pond.species then return v_basis; end if;
  select timezone into v_timezone from public.farms where id=v_pond.farm_id;
  v_today:=(now() at time zone coalesce(v_timezone,'Asia/Kolkata'))::date;
  v_price_day:=(now() at time zone 'Asia/Kolkata')::date;

  -- Use the same retained, matching biological estimate as Pond insights.
  select * into v_metric from public.pond_insights_selected_snapshot(p_pond);
  if not found or v_metric.estimated_biomass_kg is null
    or not (v_metric.estimated_biomass_kg>0 and v_metric.estimated_biomass_kg<'Infinity'::numeric)
    or v_metric.calculated_at < (v_start::timestamp at time zone coalesce(v_timezone,'Asia/Kolkata')) then
    return v_basis;
  end if;
  -- A date alone cannot distinguish a same-day close and restart. The
  -- permanent ledger link prevents a previous cycle's count being reused.
  select sample.* into v_count from public.count_samples sample
    join public.pond_cycle_record_links link on link.source_table='count_samples'
      and link.record_id=sample.id::text and link.crop_id=v_crop.id
    where sample.id=v_metric.latest_count_sample_id and sample.pond_id=p_pond
      and sample.sample_date>=v_start and sample.sample_date<=v_today;
  if not found or not (v_count.count_value>0 and v_count.count_value<'Infinity'::numeric) then return v_basis; end if;
  v_basis:=jsonb_build_object('valuation_count',v_count.count_value);
  if v_count.count_value>200 then return v_basis; end if;

  -- Exact Admin rates always win for an eligible count. Every lookup uses
  -- the current complete India publication for this pond's own species.
  select price_per_kg into v_price from public.current_reference_shrimp_prices
    where species=v_species and market_location='India' and price_date<=v_price_day
      and count_value=v_count.count_value
      and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
    order by price_date desc,created_at desc,id desc limit 1;
  if found then return jsonb_build_object('estimated_stock_value',round(v_metric.estimated_biomass_kg*v_price,2), 'valuation_count',v_count.count_value,'valuation_price_per_kg',v_price); end if;

  -- Unlisted counts retain the established fallback rules, capped at 200.
  if v_count.count_value<=100 then
    select max(count_value) into v_lower from public.current_reference_shrimp_prices
      where species=v_species and market_location='India' and price_date<=v_price_day
        and count_value>0 and count_value<v_count.count_value
        and price_per_kg>=0 and price_per_kg<'Infinity'::numeric;
    select min(count_value) into v_upper from public.current_reference_shrimp_prices
      where species=v_species and market_location='India' and price_date<=v_price_day
        and count_value>v_count.count_value and count_value<=100
        and price_per_kg>=0 and price_per_kg<'Infinity'::numeric;
    if v_lower is null or v_upper is null then return v_basis; end if;
    select price_per_kg into v_lower_price from public.current_reference_shrimp_prices
      where species=v_species and market_location='India' and count_value=v_lower and price_date<=v_price_day
        and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
      order by price_date desc,created_at desc,id desc limit 1;
    select price_per_kg into v_upper_price from public.current_reference_shrimp_prices
      where species=v_species and market_location='India' and count_value=v_upper and price_date<=v_price_day
        and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
      order by price_date desc,created_at desc,id desc limit 1;
    v_extra:=v_count.count_value-v_lower;
    if v_extra<=3 and round(v_lower_price-5*v_extra,2)>v_upper_price then
      v_anchor:=v_lower;
      v_deduction:=5*v_extra;
    else v_anchor:=v_upper;
    end if;
  elsif v_count.count_value<160 then
    v_anchor:=100;
    v_deduction:=v_count.count_value-100;
  else v_anchor:=200;
  end if;
  if v_anchor is null then return v_basis; end if;
  select price_per_kg into v_price from public.current_reference_shrimp_prices
    where species=v_species and market_location='India' and count_value=v_anchor and price_date<=v_price_day
      and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
    order by price_date desc,created_at desc,id desc limit 1;
  if not found then return v_basis; end if;
  v_price:=round(v_price-v_deduction,2);
  if v_price<0 then return v_basis; end if;
  return jsonb_build_object('estimated_stock_value',round(v_metric.estimated_biomass_kg*v_price,2), 'valuation_count',v_count.count_value,'valuation_price_per_kg',v_price);
end $$;

revoke all on function public.pond_stock_valuation_details(uuid) from public,anon,authenticated;

create or replace function public.get_live_pond_stock_value(p_pond uuid)
returns numeric language sql stable security definer set search_path='' as $$
  select (public.pond_stock_valuation_details(p_pond)->>'estimated_stock_value')::numeric;
$$;
revoke all on function public.get_live_pond_stock_value(uuid) from public,anon;
grant execute on function public.get_live_pond_stock_value(uuid) to authenticated;

create or replace function public.get_pond_insight_financials(p_pond uuid)
returns table(
  feed_cost numeric, application_cost numeric, pl_cost numeric,
  other_expenses numeric, total_expenditure numeric, estimated_stock_value numeric,
  transportation_cost numeric, valuation_count numeric, valuation_price_per_kg numeric
) language plpgsql stable security definer set search_path='' as $$
declare v_fin record; v_pl numeric; v_value jsonb;
begin
  if not public.can_view_pond_financials(p_pond) and not public.is_platform_admin() then
    raise exception 'Financial access not granted' using errcode='42501';
  end if;
  select * into v_fin from public.get_pond_cycle_financials(p_pond);
  with crop as (
    select c.*, f.timezone from public.pond_crop_cycles c
      join public.ponds p on p.id=c.pond_id join public.farms f on f.id=p.farm_id
      where c.pond_id=p_pond
      order by (c.closed_at is null) desc,c.stocking_date desc,c.created_at desc,c.id desc limit 1
  ), expenses as (
    select coalesce(sum(e.amount),0) amount from public.manual_expenses e
    where e.pond_id=p_pond
      and (lower(e.category) like '%pl purchase%' or lower(e.category) like '%seed%' or lower(e.category) like '%postlarv%')
      and lower(e.category) not like '%transport%'
      and (e.preparation_id is null or e.crop_id=(select id from crop))
      and (e.crop_id is null or e.crop_id=(select id from crop)) and (
      not exists(select 1 from crop) or
      (e.expense_date<=coalesce((select (closed_at at time zone timezone)::date from crop),'infinity'::date)
        and (e.crop_id=(select id from crop) or e.expense_date>=(select stocking_date from crop) or
          not exists(select 1 from public.pond_crop_cycles old
            where old.pond_id=p_pond and old.stocking_date<(select stocking_date from crop)))))
  )
  select expenses.amount
    +coalesce((select sum(a.pl_cost_rupees) from public.pond_nursery_transfer_allocations a
      where a.destination_crop_id=(select id from crop)),0)
    -coalesce((select sum(a.pl_cost_rupees) from public.pond_nursery_transfer_allocations a
      where a.source_crop_id=(select id from crop)),0)
    into v_pl from expenses;
  v_value:=public.pond_stock_valuation_details(p_pond);
  return query select v_fin.feed_cost,v_fin.application_cost,v_pl,
    v_fin.other_expenses-v_pl,v_fin.total_expenditure,
    (v_value->>'estimated_stock_value')::numeric,v_fin.transportation_cost,
    (v_value->>'valuation_count')::numeric,(v_value->>'valuation_price_per_kg')::numeric;
end $$;
revoke all on function public.get_pond_insight_financials(uuid) from public,anon,authenticated;
grant execute on function public.get_pond_insight_financials(uuid) to authenticated;
notify pgrst,'reload schema';
select 'Pond Insights financial details are ready' as status;
commit;
