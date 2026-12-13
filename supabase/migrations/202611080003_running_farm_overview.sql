-- Authoritative current-crop inputs for the farmer's four overview cards.
-- Money is calculated by the client from the current India reference list.
-- Biological formulas and existing Pond Insights remain unchanged.
begin;

do $$ begin
  if to_regprocedure('public.pond_cycle_history_feed_total(uuid)') is null
     or to_regprocedure('public.get_pond_operational_metrics(uuid)') is null
     or to_regprocedure('public.pond_insights_total_feed(uuid,date)') is null then
    raise exception 'Apply the current Pond Insights and cycle-history updates first.';
  end if;
end $$;

create or replace function public.get_running_farm_overview_inputs()
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare
  v record; stock record; sample record;
  metrics jsonb; payload jsonb; result jsonb:='[]'::jsonb;
  today date; available bigint; shifted bigint;
  biomass numeric; population bigint; survival numeric;
  feed numeric; feed_complete boolean; metric_matches boolean;
  retained boolean;
begin
  if not public.has_app_data_access() then
    raise exception 'Active farm access required' using errcode='42501';
  end if;

  for v in
    select p.id pond_id,p.species,p.stocking_date,p.total_stocked_pl,
           c.id crop_id,c.cycle_number,f.timezone
    from public.ponds p
    join public.farms f on f.id=p.farm_id and f.archived_at is null
    join public.pond_crop_cycles c on c.pond_id=p.id
      and c.closed_at is null and c.stocking_date=p.stocking_date
    where p.status='ACTIVE' and p.stocking_date is not null
      and p.total_stocked_pl>0 and public.can_access_pond(p.id)
      and (select count(*) from public.pond_crop_cycles open_crop
           where open_crop.pond_id=p.id and open_crop.closed_at is null)=1
    order by p.id
  loop
    today:=(now() at time zone v.timezone)::date;
    if v.stocking_date>today then continue; end if;

    -- The immutable record ledger distinguishes successive crops even if
    -- they close and restart on the same calendar day. No modeled count is
    -- substituted for the latest measured count.
    select s.id,s.count_value,s.sample_date into sample
    from public.count_samples s
    join public.pond_cycle_record_links l on l.source_table='count_samples'
      and l.record_id=s.id::text and l.crop_id=v.crop_id
    where s.pond_id=v.pond_id
      and s.sample_date between v.stocking_date and today
    order by s.sample_date desc,s.created_at desc,s.id desc limit 1;

    select * into stock from public.pond_insights_stock(v.pond_id,today);
    if stock.crop_id=v.crop_id then
      available:=stock.available_pl;
    else
      -- Older helpers break ties on created_at/id. Use the explicitly open
      -- crop's transfers if a legacy same-day restart shares that timestamp.
      select coalesce(sum(t.pl_shifted),0) into shifted
      from public.pond_nursery_transfers t
      where t.source_crop_id=v.crop_id and t.shift_date<=today;
      available:=greatest(0,v.total_stocked_pl-shifted);
    end if;

    -- Both quantities are independent of whether a biological estimate can
    -- currently be produced. The crop total includes opening feed once and
    -- moves inherited nursery feed with the surviving crop allocation.
    feed:=public.pond_cycle_history_feed_total(v.crop_id);
    select t.complete into feed_complete
      from public.pond_insights_total_feed(v.pond_id,today) t;
    if stock.crop_id is distinct from v.crop_id then
      -- Completeness belongs to the explicitly running crop as well.
      select case when c.previous_feed_kg is not null then
               c.previous_feed_through is null or today>=c.previous_feed_through
             else exists(select 1 from public.pond_nursery_transfers t
                         where t.destination_crop_id=c.id)
               or coalesce(c.registered_on-c.stocking_date between 0 and 1,false)
             end into feed_complete
      from public.pond_crop_cycles c where c.id=v.crop_id;
    end if;

    select to_jsonb(m) into metrics
      from public.get_pond_operational_metrics(v.pond_id) m;
    payload:=coalesce(metrics->'calculation_payload_json','{}'::jsonb);
    metric_matches:=metrics is not null
      and payload->>'crop_id'=v.crop_id::text
      and (payload->>'method' is distinct from 'YESTERDAY_FEED'
        or (sample.id is not null
          and metrics->>'latest_count_sample_id'=sample.id::text))
      and (payload->>'available_pl')::bigint=available;
    biomass:=case when metric_matches then (metrics->>'estimated_biomass_kg')::numeric end;
    population:=case when metric_matches then (metrics->>'estimated_population')::bigint end;
    survival:=case when metric_matches then (metrics->>'estimated_survival_percent')::numeric end;
    retained:=coalesce(biomass is not null and
      (coalesce((payload->>'fcr_frozen')::boolean,false)
       or (payload->>'basis_date')::date<today),false);

    -- With no stock left after a nursery shift, biomass/population are known
    -- zeros even when the growth model has no estimate. Survival has no
    -- denominator; feed remains part of this running cycle's records.
    if available=0 then
      biomass:=0; population:=0; survival:=null; retained:=false;
    end if;
    result:=result||jsonb_build_array(jsonb_build_object(
      'pond_id',v.pond_id,'crop_id',v.crop_id,'species',v.species,
      'count_value',sample.count_value,'biomass_kg',biomass,
      'estimated_population',population,'available_pl',available,
      'survival_percent',survival,'total_feed_kg',feed,
      'total_feed_complete',coalesce(feed_complete,false),
      'has_retained_estimate',retained,
      'can_view_value',public.can_view_pond_financials(v.pond_id)
    ));
  end loop;
  return result;
end $$;

revoke all on function public.get_running_farm_overview_inputs() from public,anon,authenticated;
grant execute on function public.get_running_farm_overview_inputs() to authenticated;
comment on function public.get_running_farm_overview_inputs() is
  'Authorized running-crop operational inputs; never includes previous closed crops, financial amounts, or inferred count samples.';
notify pgrst,'reload schema';
commit;
