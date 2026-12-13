-- Refined Pond insights rules: transfer-aware stock, feed-derived survival
-- after DOC25, and dated count estimates whose FCR freezes with the estimate.
-- Additive follow-up to 202610180001; safe to apply again in SQL Editor.
begin;

-- Original PL remains a purchase/history fact. Outbound nursery transfers
-- reduce the stock currently available in this particular physical pond.
create or replace function public.pond_insights_stock(p_pond uuid, p_asof date)
returns table(crop_id uuid, original_pl bigint, available_pl bigint,
              shifted_pl bigint, last_shift_date date, stock_signature text)
language sql stable security definer set search_path='' as $$
  select c.id, p.total_stocked_pl,
         greatest(0,p.total_stocked_pl-coalesce(t.shifted,0))::bigint,
         coalesce(t.shifted,0)::bigint, t.last_shift,
         pg_catalog.md5(coalesce(t.signature,''))
  from public.ponds p
  left join lateral (
    select x.id from public.pond_crop_cycles x where x.pond_id=p.id
    order by x.stocking_date desc,x.created_at desc,x.id desc limit 1
  ) c on true
  left join lateral (
    select sum(x.pl_shifted) shifted,max(x.shift_date) last_shift,
           string_agg(x.id::text||':'||x.shift_date::text||':'||x.pl_shifted::text,
                      ',' order by x.shift_date,x.id) signature
    from public.pond_nursery_transfers x
    where x.source_crop_id=c.id and x.shift_date<=p_asof
  ) t on true
  where p.id=p_pond
$$;
revoke all on function public.pond_insights_stock(uuid,date) from public,anon,authenticated;

-- Opening feed is a single balance through its stated cutoff. It cannot be
-- distributed over earlier days when reconstructing an old count estimate.
-- A nursery destination begins its own records on physical arrival, even
-- though its biological DOC continues from the original stocking date.
create or replace function public.pond_insights_total_feed(p_pond uuid,p_through date)
returns table(total_kg numeric,complete boolean)
language plpgsql stable security definer set search_path='' as $$
declare c public.pond_crop_cycles; first_day date; is_transfer boolean;
begin
  if not public.can_access_pond(p_pond) and not public.is_platform_admin() then
    raise exception 'Pond access not granted' using errcode='42501';
  end if;
  select * into c from public.pond_crop_cycles where pond_id=p_pond
    order by stocking_date desc,created_at desc,id desc limit 1;
  select stocking_date into first_day from public.ponds where id=p_pond;
  if first_day is null or p_through is null or p_through<first_day then
    return query select null::numeric,false; return;
  end if;
  select exists(select 1 from public.pond_nursery_transfers t
                where t.destination_crop_id=c.id) into is_transfer;
  return query select
    case when c.previous_feed_kg is not null and
                   (c.previous_feed_through is null or p_through>=c.previous_feed_through)
         then c.previous_feed_kg else 0 end + coalesce(sum(e.quantity_kg),0),
    case when c.previous_feed_kg is not null then
           c.previous_feed_through is null or p_through>=c.previous_feed_through
         else is_transfer or coalesce(c.registered_on-c.stocking_date between 0 and 1,false)
    end
  from public.pond_feed_entries e
  where e.pond_id=p_pond and e.feed_date>=first_day and e.feed_date<=p_through
    and (c.previous_feed_kg is null or c.previous_feed_through is null or
         p_through<c.previous_feed_through or e.feed_date>c.previous_feed_through);
end $$;
revoke all on function public.pond_insights_total_feed(uuid,date) from public,anon;
grant execute on function public.pond_insights_total_feed(uuid,date) to authenticated;

create or replace function public.refresh_feed_derived_biomass(p_pond uuid)
returns void language plpgsql security definer set search_path='' as $$
declare
  p public.ponds; crop public.pond_crop_cycles;
  c public.count_samples; previous public.count_samples;
  latest public.pond_metric_snapshots;
  stock record;
  farm_timezone text; today date; basis_day date; feed_day date;
  doc integer; age integer; method text; waiting_for text;
  w numeric; rate numeric; feed numeric; biomass numeric;
  population bigint; survival numeric; daily_growth numeric;
  total_feed numeric; feed_complete boolean;
begin
  select * into p from public.ponds where id=p_pond and status='ACTIVE';
  if not found or p.stocking_date is null or p.total_stocked_pl<=0 then return; end if;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_pond::text,1831));
  select timezone into farm_timezone from public.farms where id=p.farm_id;
  today:=(now() at time zone farm_timezone)::date;
  doc:=today-coalesce(p.culture_origin_date,p.stocking_date);
  if doc<0 then return; end if;
  select * into crop from public.pond_crop_cycles where pond_id=p_pond
    order by stocking_date desc,created_at desc,id desc limit 1;
  select * into stock from public.pond_insights_stock(p_pond,today);
  select * into c from public.count_samples
    where pond_id=p_pond and sample_date between p.stocking_date and today
    order by sample_date desc,created_at desc,id desc limit 1;

  basis_day:=today;
  if doc<=25 then method:='DENSITY_DOC';
  elsif doc<=30 or (doc<=44 and c.id is null) then method:='DENSITY_FEED';
  else method:='YESTERDAY_FEED'; end if;

  if method in ('DENSITY_DOC','DENSITY_FEED') then
    if p.species='VANNAMEI' and p.area_square_meters>0 and stock.available_pl>0 then
      w:=public.pond_insights_weight((stock.available_pl*0.95/p.area_square_meters)::numeric,doc);
    end if;
    if w is null then waiting_for:='GROWTH_MODEL'; end if;
  elsif c.id is not null then
    w:=1000.0/c.count_value;
    age:=today-c.sample_date;
    -- Search for the last valid estimate of THIS exact count and stock state.
    -- A newer waiting placeholder must not hide a usable dated estimate.
    select m.* into latest from public.pond_metric_snapshots m
    where m.pond_id=p_pond and m.estimated_biomass_kg is not null
      and m.latest_count_sample_id=c.id
      and m.calculated_at>=coalesce(crop.created_at,p.stocking_date::timestamp at time zone farm_timezone)
      and (m.calculation_payload_json->>'count_value')::numeric=c.count_value
      and case when m.calculation_payload_json->>'count_updated_at' is null
        then m.calculated_at>=c.updated_at
        else (m.calculation_payload_json->>'count_updated_at')::timestamptz=c.updated_at end
      and coalesce((m.calculation_payload_json->>'count_sample_date')::date,
            (m.calculated_at at time zone farm_timezone)::date-
              (m.calculation_payload_json->>'count_age_days')::integer)=c.sample_date
      and (m.calculation_payload_json->>'crop_id' is null or
           m.calculation_payload_json->>'crop_id'=crop.id::text)
      and case when m.calculation_payload_json->>'stock_signature' is not null then
            m.calculation_payload_json->>'stock_signature'=stock.stock_signature and
            (m.calculation_payload_json->>'available_pl')::bigint=stock.available_pl
          else stock.shifted_pl=0 and
            (m.calculation_payload_json->>'total_stocked_pl')::bigint=stock.original_pl and not exists(
            select 1 from public.pond_nursery_transfers t where t.destination_crop_id=crop.id)
          end
    order by m.calculated_at desc,m.id desc limit 1;
    if age>5 and latest.id is not null then return; end if;
    if age>5 then
      basis_day:=greatest(c.sample_date,p.stocking_date+1,stock.last_shift_date+1);
    end if;
  else waiting_for:='COUNT'; end if;

  if method='DENSITY_DOC' then
    biomass:=stock.available_pl*0.95*w/1000;
    population:=case when w is not null then round(stock.available_pl*0.95) end;
    survival:=case when w is not null then 95 end;
  else
    if p.species='VANNAMEI' then rate:=public.pond_insights_feed_percent(w);
    else
      select r.feed_percent into rate from public.feed_rules r
      where r.species=p.species and r.active and r.effective_from<=now()
        and (r.effective_to is null or r.effective_to>now())
        and w>=r.min_abw_g and w<r.max_abw_g
      order by r.version desc,r.effective_from desc limit 1;
    end if;
    feed_day:=basis_day-1;
    -- Feed before an outward shift describes a different physical population.
    -- Arrival-day feed is allowed; source and destination remain independent.
    if basis_day<=today and feed_day>=p.stocking_date and
       (stock.last_shift_date is null or feed_day>=stock.last_shift_date) then
      select sum(e.quantity_kg) into feed from public.pond_feed_entries e
        where e.pond_id=p_pond and e.feed_date=feed_day;
    end if;
    if feed is not null and rate>0 and stock.available_pl>0 then
      biomass:=feed/(rate/100);
      population:=round(biomass*1000/w);
      survival:=population*100.0/stock.available_pl;
    elsif latest.id is not null then return;
    elsif waiting_for is null then
      waiting_for:=case when w is null then 'COUNT'
                        when rate is null then 'FEED_RULE'
                        else 'YESTERDAY_FEED' end;
    end if;
  end if;

  if c.id is not null then
    select * into previous from public.count_samples
      where pond_id=p_pond and sample_date>=p.stocking_date and sample_date<c.sample_date
      order by sample_date desc,created_at desc,id desc limit 1;
    if previous.id is not null then
      daily_growth:=(1000.0/c.count_value-1000.0/previous.count_value)/(c.sample_date-previous.sample_date);
    end if;
  end if;
  select t.total_kg,t.complete into total_feed,feed_complete
    from public.pond_insights_total_feed(p_pond,basis_day) t;
  insert into public.pond_metric_snapshots(
    pond_id,calculated_at,latest_count_sample_id,feed_window_days,average_daily_feed_kg,
    estimated_biomass_kg,estimated_population,estimated_survival_percent,
    daily_growth_g,weekly_growth_g,fcr,rule_version,calculation_payload_json
  ) values (
    p_pond,clock_timestamp(),case when method='YESTERDAY_FEED' then c.id end,
    case when feed is not null then 1 else 0 end,feed,biomass,population,survival,
    daily_growth,daily_growth*7,
    case when feed_complete and biomass>0 then total_feed/biomass end,20261018,
    jsonb_build_object(
      'protocol_revision',2,'crop_id',crop.id,'method',method,'doc',doc,
      'assumed_survival_percent',case when method='DENSITY_DOC' then 95 end,
      'average_body_weight_g',w,'feed_percent',rate,
      'count_value',case when method='YESTERDAY_FEED' then c.count_value end,
      'count_sample_date',case when method='YESTERDAY_FEED' then c.sample_date end,
      'count_updated_at',case when method='YESTERDAY_FEED' then c.updated_at end,
      'count_age_days',age,'feed_date',feed_day,'basis_date',basis_day,
      'feed_valid_from',greatest(p.stocking_date,stock.last_shift_date),
      'fcr_basis_date',basis_day,'fcr_feed_kg',total_feed,
      'fcr_feed_complete',feed_complete,'fcr_frozen',coalesce(age>5,false),
      'total_stocked_pl',stock.original_pl,'available_pl',stock.available_pl,
      'shifted_pl',stock.shifted_pl,'stock_signature',stock.stock_signature,
      'last_shift_date',stock.last_shift_date,'total_feed_kg',total_feed,
      'total_feed_complete',feed_complete,'species',p.species,'waiting_for',waiting_for
    )
  );
end $$;
revoke all on function public.refresh_feed_derived_biomass(uuid) from public,anon,authenticated;

-- Both the biological read and financial valuation select the same current
-- crop/count/stock estimate. This helper performs no writes and is private;
-- its public callers enforce their respective pond/financial permissions.
create or replace function public.pond_insights_selected_snapshot(p_pond uuid)
returns setof public.pond_metric_snapshots
language plpgsql stable security definer set search_path='' as $$
declare
  today date; stock record;
  p public.ponds; crop public.pond_crop_cycles; current_count public.count_samples;
  farm_timezone text; doc integer; expected_method text;
begin
  select * into p from public.ponds where id=p_pond;
  if not found or p.stocking_date is null then return; end if;
  select timezone into farm_timezone from public.farms where id=p.farm_id;
  today:=(now() at time zone farm_timezone)::date;
  doc:=today-coalesce(p.culture_origin_date,p.stocking_date);
  select * into crop from public.pond_crop_cycles where pond_id=p_pond
    order by stocking_date desc,created_at desc,id desc limit 1;
  select * into current_count from public.count_samples
    where pond_id=p_pond and sample_date between p.stocking_date and today
    order by sample_date desc,created_at desc,id desc limit 1;
  expected_method:=case when doc<=25 then 'DENSITY_DOC'
    when doc<=30 or (doc<=44 and current_count.id is null) then 'DENSITY_FEED'
    else 'YESTERDAY_FEED' end;
  select * into stock from public.pond_insights_stock(p_pond,today);
  return query select m.* from public.pond_metric_snapshots m
  where m.pond_id=p_pond
    and m.calculated_at>=coalesce(crop.created_at,p.stocking_date::timestamp at time zone farm_timezone)
    and (m.calculation_payload_json->>'crop_id' is null or
         m.calculation_payload_json->>'crop_id'=crop.id::text)
    and case when expected_method='YESTERDAY_FEED' and current_count.id is not null then
      m.latest_count_sample_id=current_count.id and
      (m.calculation_payload_json->>'count_value')::numeric=current_count.count_value and
      (case when m.calculation_payload_json->>'count_updated_at' is null
        then m.calculated_at>=current_count.updated_at
        else (m.calculation_payload_json->>'count_updated_at')::timestamptz=current_count.updated_at end) and
      coalesce((m.calculation_payload_json->>'count_sample_date')::date,
               (m.calculated_at at time zone farm_timezone)::date-
                 (m.calculation_payload_json->>'count_age_days')::integer)=current_count.sample_date
      and case when m.calculation_payload_json->>'stock_signature' is not null then
        m.calculation_payload_json->>'stock_signature'=stock.stock_signature and
        (m.calculation_payload_json->>'available_pl')::bigint=stock.available_pl
      else stock.shifted_pl=0 and
        (m.calculation_payload_json->>'total_stocked_pl')::bigint=stock.original_pl and not exists(
        select 1 from public.pond_nursery_transfers t where t.destination_crop_id=crop.id)
      end
    else m.calculation_payload_json->>'method'=expected_method and
         (m.calculation_payload_json->>'doc')::integer=doc and
         m.calculation_payload_json->>'stock_signature'=stock.stock_signature
    end
  order by case when expected_method='YESTERDAY_FEED' then
                  m.estimated_biomass_kg is not null else false end desc,
           m.calculated_at desc,m.id desc limit 1;
end $$;
revoke all on function public.pond_insights_selected_snapshot(uuid) from public,anon,authenticated;

-- Current feed totals remain live. A stale count's stored FCR and biological
-- estimate stay together instead of mixing dated biomass with today's feed.
create or replace function public.get_pond_operational_metrics(p_pond uuid)
returns table(calculated_at timestamptz,latest_count_sample_id uuid,
  feed_window_days integer,average_daily_feed_kg numeric,estimated_biomass_kg numeric,
  estimated_population bigint,estimated_survival_percent numeric,daily_growth_g numeric,
  weekly_growth_g numeric,fcr numeric,rule_version integer,calculation_payload_json jsonb)
language plpgsql volatile security definer set search_path='' as $$
declare
  today date; total_feed numeric; feed_complete boolean; stock record;
  p public.ponds; farm_timezone text;
begin
  if not public.can_access_pond(p_pond) and not public.is_platform_admin() then
    raise exception 'Pond access not granted' using errcode='42501';
  end if;
  perform public.refresh_feed_derived_biomass(p_pond);
  select * into p from public.ponds where id=p_pond;
  select timezone into farm_timezone from public.farms where id=p.farm_id;
  today:=(now() at time zone farm_timezone)::date;
  select * into stock from public.pond_insights_stock(p_pond,today);
  select t.total_kg,t.complete into total_feed,feed_complete
    from public.pond_insights_total_feed(p_pond,today) t;
  return query
  select m.calculated_at,m.latest_count_sample_id,m.feed_window_days,
    m.average_daily_feed_kg,m.estimated_biomass_kg,m.estimated_population,
    m.estimated_survival_percent,m.daily_growth_g,m.weekly_growth_g,
    case when c.id is not null and today-c.sample_date>5 then m.fcr
         when feed_complete and m.estimated_biomass_kg>0 then total_feed/m.estimated_biomass_kg
         else null end,
    m.rule_version,m.calculation_payload_json||jsonb_build_object(
      'total_feed_kg',total_feed,'total_feed_complete',feed_complete,
      'total_stocked_pl',stock.original_pl,'available_pl',stock.available_pl,
      'shifted_pl',stock.shifted_pl,'last_shift_date',stock.last_shift_date,
      'feed_valid_from',greatest(p.stocking_date,stock.last_shift_date),
      'fcr_basis_date',case when c.id is not null and today-c.sample_date>5
        then coalesce(m.calculation_payload_json->>'fcr_basis_date',
                      m.calculation_payload_json->>'basis_date',
                      ((m.calculated_at at time zone farm_timezone)::date)::text)
        else today::text end,
      'fcr_frozen',c.id is not null and today-c.sample_date>5)
  from public.pond_insights_selected_snapshot(p_pond) m
  left join public.count_samples c on c.id=m.latest_count_sample_id;
end $$;
revoke all on function public.get_pond_operational_metrics(uuid) from public,anon;
grant execute on function public.get_pond_operational_metrics(uuid) to authenticated;

-- Preserve existing pricing and financial authorization; only the chosen
-- biological snapshot changes so valuation agrees with Pond insights.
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
  -- Today Prices is published on the India date, independently of DB timezone.
  v_price_day:=(now() at time zone 'Asia/Kolkata')::date;

  -- Use exactly the current estimate selected for Pond insights, including
  -- a retained matching count result behind a later waiting placeholder.
  select * into v_metric from public.pond_insights_selected_snapshot(p_pond);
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

commit;
