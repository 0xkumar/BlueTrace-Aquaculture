-- Current Pond Insights use today's recorded feed, falling back to yesterday
-- only when today has no feed/fasting record. Costs and Store sourcing do not
-- affect biological feed quantities. Historical stale-count retention stays dated.
begin;

do $$ begin
  if to_regprocedure('public.pond_insights_selected_snapshot(uuid)') is null
     or to_regclass('public.pond_cycle_record_links') is null then
    raise exception 'Apply the Pond Overview weight-stages database update before this update.';
  end if;
end $$;

-- Current-crop quantities also define the FCR numerator. A new crop can
-- begin on the same calendar day an old crop closes, so dates alone do not
-- establish ownership. Opening balances and their completeness rules are kept.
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
  join public.pond_cycle_record_links l on l.source_table='pond_feed_entries'
    and l.record_id=e.id::text and l.crop_id=c.id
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
  elsif doc<=30 or (doc<=45 and c.id is null) then method:='DENSITY_FEED';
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
    -- Current estimates prefer today's recorded total. A recorded fasting day
    -- is explicitly zero, so it must not borrow a positive total from yesterday.
    -- Keep the established method identifier for exact-count snapshot matching;
    -- feed_date identifies the actual chosen day in both current and old clients.
    if coalesce(age,0)<=5 then
      foreach feed_day in array array[today,today-1] loop
        -- Arrival/shift-day feed is eligible, but feed before the most recent
        -- outward shift describes a different population in this physical pond.
        if feed_day>=p.stocking_date and
           (stock.last_shift_date is null or feed_day>=stock.last_shift_date) then
          select sum(e.quantity_kg) into feed from public.pond_feed_entries e
            join public.pond_cycle_record_links l on l.source_table='pond_feed_entries'
              and l.record_id=e.id::text and l.crop_id=crop.id
            where e.pond_id=p_pond and e.feed_date=feed_day;
          if feed is null and exists(
            select 1 from public.pond_feed_day_details d
              join public.pond_cycle_record_links l on l.source_table='pond_feed_day_details'
                and l.record_id=d.pond_id::text||':'||d.feed_date::text and l.crop_id=crop.id
            where d.pond_id=p_pond and d.feed_date=feed_day and d.fasting
          ) then feed:=0; end if;
        end if;
        exit when feed is not null;
      end loop;
    else
      -- A stale count without a retained estimate reconstructs its historical
      -- basis from the previous day, preserving the existing dated/FCR policy.
      feed_day:=basis_day-1;
      if basis_day<=today and feed_day>=p.stocking_date and
         (stock.last_shift_date is null or feed_day>=stock.last_shift_date) then
        select sum(e.quantity_kg) into feed from public.pond_feed_entries e
          join public.pond_cycle_record_links l on l.source_table='pond_feed_entries'
            and l.record_id=e.id::text and l.crop_id=crop.id
          where e.pond_id=p_pond and e.feed_date=feed_day;
      end if;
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
      'protocol_revision',3,'crop_id',crop.id,'method',method,'doc',doc,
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

-- get_pond_operational_metrics already calculates current FCR only when total
-- feed quantity is complete and selected biomass is positive, and preserves a
-- stale count's frozen FCR. It consumes this refreshed snapshot without changes.
notify pgrst,'reload schema';
commit;
