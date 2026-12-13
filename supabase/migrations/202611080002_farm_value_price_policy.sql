-- Farmer-confirmed valuation policy: India prices only, exact Admin rates
-- first through 200 count/kg, and no valuation above 200 count/kg.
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
    where pond_id=p_pond order by stocking_date desc,cycle_number desc limit 1;
  if not found then return null; end if;
  if v_crop.closed_at is not null then return 0; end if;
  v_start:=v_crop.stocking_date;
  v_species:=v_crop.species;
  if v_start<>v_pond.stocking_date or v_species<>v_pond.species then return null; end if;
  select timezone into v_timezone from public.farms where id=v_pond.farm_id;
  v_today:=(now() at time zone coalesce(v_timezone,'Asia/Kolkata'))::date;
  v_price_day:=(now() at time zone 'Asia/Kolkata')::date;

  -- Use the same retained, matching biological estimate as Pond insights.
  select * into v_metric from public.pond_insights_selected_snapshot(p_pond);
  if not found or v_metric.estimated_biomass_kg is null
    or not (v_metric.estimated_biomass_kg>0 and v_metric.estimated_biomass_kg<'Infinity'::numeric)
    or v_metric.calculated_at < (v_start::timestamp at time zone coalesce(v_timezone,'Asia/Kolkata')) then
    return null;
  end if;
  -- A date alone cannot distinguish a same-day close and restart. The
  -- permanent ledger link prevents a previous cycle's count being reused.
  select sample.* into v_count from public.count_samples sample
    join public.pond_cycle_record_links link on link.source_table='count_samples'
      and link.record_id=sample.id::text and link.crop_id=v_crop.id
    where sample.id=v_metric.latest_count_sample_id and sample.pond_id=p_pond
      and sample.sample_date>=v_start and sample.sample_date<=v_today;
  if not found or not (v_count.count_value>0 and v_count.count_value<'Infinity'::numeric) then return null; end if;
  if v_count.count_value>200 then return null; end if;

  -- Exact Admin rates always win for an eligible count. Every lookup uses
  -- the current complete India publication for this pond's own species.
  select price_per_kg into v_price from public.current_reference_shrimp_prices
    where species=v_species and market_location='India' and price_date<=v_price_day
      and count_value=v_count.count_value
      and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
    order by price_date desc,created_at desc,id desc limit 1;
  if found then return round(v_metric.estimated_biomass_kg*v_price,2); end if;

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
    if v_lower is null or v_upper is null then return null; end if;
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
  if v_anchor is null then return null; end if;
  select price_per_kg into v_price from public.current_reference_shrimp_prices
    where species=v_species and market_location='India' and count_value=v_anchor and price_date<=v_price_day
      and price_per_kg>=0 and price_per_kg<'Infinity'::numeric
    order by price_date desc,created_at desc,id desc limit 1;
  if not found then return null; end if;
  v_price:=round(v_price-v_deduction,2);
  if v_price<0 then return null; end if;
  return round(v_metric.estimated_biomass_kg*v_price,2);
end $$;
revoke all on function public.get_live_pond_stock_value(uuid) from public,anon;
grant execute on function public.get_live_pond_stock_value(uuid) to authenticated;

notify pgrst,'reload schema';
commit;
