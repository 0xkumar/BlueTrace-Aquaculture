-- Sampling mutations must invalidate both biology and growth, including old
-- cached estimates whose previous (rather than latest) sample was corrected.
begin;

-- Revision checks remain reliable even for two saves in one transaction.
create or replace function public.touch_sampling_revision() returns trigger
language plpgsql set search_path='' as $$
begin
  new.updated_at:=case when tg_op='UPDATE' then greatest(clock_timestamp(),old.updated_at+interval '1 microsecond') else clock_timestamp() end;
  return new;
end $$;
revoke all on function public.touch_sampling_revision() from public,anon,authenticated;
drop trigger if exists zz_sampling_revision on public.count_samples;
create trigger zz_sampling_revision before insert or update on public.count_samples
  for each row execute function public.touch_sampling_revision();

create or replace function public.invalidate_sampling_estimates() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_pond uuid:=coalesce(new.pond_id,old.pond_id);
begin
  perform 1 from public.ponds where id=v_pond for update;
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_pond::text,1831));
  if tg_op='INSERT' and exists(select 1 from public.audit_logs
      where entity_type='count_sample' and entity_id=new.id and action='RECORD_DELETED') then
    raise exception 'This sample was deleted elsewhere. Reload before adding a new observation.' using errcode='40001';
  end if;
  -- Preserve historical snapshots for audit; stop them from supplying current
  -- results after any sample in their growth calculation changes.
  update public.pond_metric_snapshots m
    set calculation_payload_json=coalesce(m.calculation_payload_json,'{}'::jsonb)||jsonb_build_object('sampling_invalidated',true)
    where m.pond_id=v_pond and not coalesce((m.calculation_payload_json->>'sampling_invalidated')::boolean,false);
  if tg_op='DELETE' then
    -- The original FK does not allow removing a sampled observation while a
    -- snapshot references it. Keep its identity in the archived payload.
    update public.pond_metric_snapshots m set latest_count_sample_id=null,
      calculation_payload_json=coalesce(m.calculation_payload_json,'{}'::jsonb)||jsonb_build_object('removed_count_sample_id',old.id)
      where m.latest_count_sample_id=old.id;
    return old;
  end if;
  return new;
end $$;
revoke all on function public.invalidate_sampling_estimates() from public,anon,authenticated;
drop trigger if exists invalidate_sampling_estimates on public.count_samples;
create trigger invalidate_sampling_estimates before insert or update or delete
  on public.count_samples for each row execute function public.invalidate_sampling_estimates();

-- Recalculate after removal too. Existing insert/update callers keep their
-- current behavior, including older clients using the original daily upsert.
drop trigger if exists pond_count_refresh_biomass on public.count_samples;
create trigger pond_count_refresh_biomass after insert or update or delete
  on public.count_samples for each row execute function public.refresh_biomass_after_count_change();

create or replace function public.save_sampling_observation(
  p_pond uuid,p_entry uuid,p_date date,p_count numeric,p_notes text,p_expected_revision timestamptz
) returns jsonb language plpgsql security definer set search_path='' as $$
declare pond public.ponds; crop public.pond_crop_cycles; previous public.count_samples; saved public.count_samples; today date;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into pond from public.ponds where id=p_pond for update;
  select * into crop from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=pond.farm_id;
  if p_entry is null or pond.status is distinct from 'ACTIVE' or crop.id is null
    or p_date is null or p_date<greatest(crop.stocking_date,pond.nursery_effective_date) or p_date>today then
    raise exception 'Choose a sampling date during the active pond cycle.' using errcode='22023'; end if;
  if p_count is null or p_count<=0 or p_count>99999999.99 or p_count<>round(p_count,2) then
    raise exception 'Enter a count greater than zero with up to 2 decimal places.' using errcode='22023'; end if;
  if exists(select 1 from public.audit_logs where action='RECORD_DELETED' and entity_type='count_sample' and entity_id=p_entry) then
    raise exception 'This sample was deleted elsewhere. Reload before adding a new observation.' using errcode='40001'; end if;
  select * into previous from public.count_samples where id=p_entry for update;
  if found then
    if previous.pond_id<>p_pond then raise exception 'Sample belongs to another pond' using errcode='42501'; end if;
    if not exists(select 1 from public.pond_cycle_record_links where source_table='count_samples' and record_id=p_entry::text and crop_id=crop.id) then
      raise exception 'This sample belongs to a previous pond cycle.' using errcode='22023'; end if;
    -- Retry a committed Save after its response was lost, without a new row.
    if previous.sample_date=p_date and previous.count_value=p_count and coalesce(previous.notes,'')=coalesce(trim(p_notes),'') then
      return to_jsonb(previous);
    end if;
    if p_expected_revision is null or previous.updated_at is distinct from p_expected_revision then
      raise exception 'This sample changed elsewhere. Reload before editing it.' using errcode='40001'; end if;
  elsif p_expected_revision is not null then
    raise exception 'This sample was removed elsewhere. Reload before adding a new observation.' using errcode='40001';
  end if;
  if exists(select 1 from public.count_samples where pond_id=p_pond and sample_date=p_date and id<>p_entry) then
    raise exception 'A sample already exists for this date. Reload before editing it.' using errcode='40001'; end if;
  if previous.id is null then
    insert into public.count_samples(id,pond_id,sample_date,count_value,notes,entered_by)
      values(p_entry,p_pond,p_date,p_count,trim(p_notes),auth.uid()) returning * into saved;
  else
    update public.count_samples set sample_date=p_date,count_value=p_count,notes=trim(p_notes),entered_by=auth.uid()
      where id=p_entry returning * into saved;
  end if;
  return to_jsonb(saved);
end $$;
revoke all on function public.save_sampling_observation(uuid,uuid,date,numeric,text,timestamptz) from public,anon;
grant execute on function public.save_sampling_observation(uuid,uuid,date,numeric,text,timestamptz) to authenticated;

create or replace function public.delete_sampling_observation(p_pond uuid,p_entry uuid,p_expected_revision timestamptz)
returns void language plpgsql security definer set search_path='' as $$
declare pond public.ponds; crop public.pond_crop_cycles; previous public.count_samples;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into pond from public.ponds where id=p_pond for update;
  select * into crop from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  if p_entry is null or pond.status is distinct from 'ACTIVE' or crop.id is null then
    raise exception 'Start an active pond cycle first.' using errcode='22023'; end if;
  select * into previous from public.count_samples where id=p_entry for update;
  if not found then return; end if;
  if previous.pond_id<>p_pond then raise exception 'Sample belongs to another pond' using errcode='42501'; end if;
  if previous.sample_date<greatest(crop.stocking_date,pond.nursery_effective_date) or not exists(
      select 1 from public.pond_cycle_record_links where source_table='count_samples' and record_id=p_entry::text and crop_id=crop.id) then
    raise exception 'This sample belongs to a previous pond cycle.' using errcode='22023'; end if;
  if p_expected_revision is null or previous.updated_at is distinct from p_expected_revision then
    raise exception 'This sample changed elsewhere. Reload before deleting it.' using errcode='40001'; end if;
  delete from public.count_samples where id=p_entry;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id)
    values(auth.uid(),'RECORD_DELETED','count_sample',p_entry);
end $$;
revoke all on function public.delete_sampling_observation(uuid,uuid,timestamptz) from public,anon;
grant execute on function public.delete_sampling_observation(uuid,uuid,timestamptz) to authenticated;

-- Retained snapshots are history, not current inputs after a sampling change.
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
      and not coalesce((m.calculation_payload_json->>'sampling_invalidated')::boolean,false)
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
    when doc<=30 or (doc<=45 and current_count.id is null) then 'DENSITY_FEED'
    else 'YESTERDAY_FEED' end;
  select * into stock from public.pond_insights_stock(p_pond,today);
  return query select m.* from public.pond_metric_snapshots m
  where m.pond_id=p_pond
    and not coalesce((m.calculation_payload_json->>'sampling_invalidated')::boolean,false)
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

notify pgrst,'reload schema';
commit;
