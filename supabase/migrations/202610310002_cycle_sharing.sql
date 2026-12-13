-- Explicit, read-only sharing of one running crop. Existing tenancy/write
-- policies remain unchanged; six-character codes are not farm permissions.
begin;

do $$ begin
  if to_regclass('public.pond_cycle_record_links') is null
     or to_regprocedure('public.pond_cycle_history_feed_total(uuid)') is null then
    raise exception 'Apply the pond cycle history database update before cycle sharing.';
  end if;
end $$;

-- Codes remain reserved after revocation/closure so an old code can never
-- accidentally resolve to another farmer's crop. Absent rows mean PRIVATE.
create table if not exists public.pond_cycle_shares (
  crop_id uuid primary key references public.pond_crop_cycles(id) on delete cascade,
  share_code text not null unique check (share_code ~ '^[a-z0-9]{6}$'),
  enabled boolean not null default false,
  published_by uuid not null references public.profiles(id),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp()
);
create table if not exists public.pond_share_lookup_limits (
  user_id uuid not null references public.profiles(id) on delete cascade,
  scope text not null check (scope in ('SEARCH','DETAIL')),
  window_started_at timestamptz not null,
  attempts integer not null check (attempts > 0),
  primary key (user_id,scope)
);
-- Successful lookups can refresh more often without allowing 600 new guesses
-- per hour. This registry is never an access grant: each read rechecks sharing.
create table if not exists public.pond_share_successful_lookups (
  user_id uuid not null references public.profiles(id) on delete cascade,
  crop_id uuid not null references public.pond_cycle_shares(crop_id) on delete cascade,
  primary key (user_id,crop_id)
);
alter table public.pond_cycle_shares enable row level security;
alter table public.pond_share_lookup_limits enable row level security;
alter table public.pond_share_successful_lookups enable row level security;
revoke all on public.pond_cycle_shares,public.pond_share_lookup_limits,
  public.pond_share_successful_lookups from public,anon,authenticated;

create or replace function public.pond_share_active_user() returns boolean
language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and exists (
    select 1 from public.profiles where id=auth.uid() and status='ACTIVE'
  )
$$;
revoke all on function public.pond_share_active_user() from public,anon,authenticated;

-- A positive allowlist prevents future table columns from becoming public.
create or replace function public.pond_share_fields(p_row jsonb,p_fields text[]) returns jsonb
language sql immutable set search_path='' as $$
  select coalesce(jsonb_object_agg(e.key,e.value),'{}'::jsonb)
  from jsonb_each(p_row) e where e.key=any(p_fields)
$$;
revoke all on function public.pond_share_fields(jsonb,text[]) from public,anon,authenticated;

create or replace function public.consume_pond_share_lookup(p_scope text) returns boolean
language plpgsql volatile security definer set search_path='' as $$
declare v_attempts integer; v_limit integer; v_now timestamptz:=clock_timestamp();
begin
  if not public.pond_share_active_user() then
    raise exception 'Sign in with an active BlueTrace account' using errcode='42501';
  end if;
  v_limit:=case p_scope when 'SEARCH' then 60 when 'DETAIL' then 600 else null end;
  if v_limit is null then raise exception 'Invalid lookup scope' using errcode='22023'; end if;
  insert into public.pond_share_lookup_limits(user_id,scope,window_started_at,attempts)
  values(auth.uid(),p_scope,v_now,1)
  on conflict(user_id,scope) do update set
    window_started_at=case when pond_share_lookup_limits.window_started_at<=v_now-interval '1 hour'
      then v_now else pond_share_lookup_limits.window_started_at end,
    attempts=case when pond_share_lookup_limits.window_started_at<=v_now-interval '1 hour'
      then 1 else least(pond_share_lookup_limits.attempts+1,v_limit+1) end
  returning attempts into v_attempts;
  return v_attempts<=v_limit;
end $$;
revoke all on function public.consume_pond_share_lookup(text) from public,anon,authenticated;

create or replace function public.get_pond_cycle_sharing(p_pond uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_result jsonb;
begin
  if not public.has_app_data_access() or not exists (
    select 1 from public.ponds p join public.farms f on f.id=p.farm_id
    where p.id=p_pond and f.owner_user_id=auth.uid() and f.archived_at is null
  ) then raise exception 'Only the farm owner can manage cycle sharing' using errcode='42501'; end if;
  select jsonb_build_object('crop_id',c.id,
    'visibility',case when s.enabled and s.published_by=auth.uid() then 'EVERYONE' else 'PRIVATE' end,
    'share_code',case when s.enabled and s.published_by=auth.uid() then s.share_code else null end)
  into v_result from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id
  left join public.pond_cycle_shares s on s.crop_id=c.id
  where p.id=p_pond and p.status='ACTIVE' and c.closed_at is null;
  return v_result;
end $$;
revoke all on function public.get_pond_cycle_sharing(uuid) from public,anon,authenticated;
grant execute on function public.get_pond_cycle_sharing(uuid) to authenticated;

create or replace function public.set_pond_cycle_sharing(p_pond uuid,p_visibility text) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare
  v_pond public.ponds; v_crop public.pond_crop_cycles; v_code text;
  v_bytes bytea; v_byte integer; v_index integer; v_attempt integer;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select * into v_pond from public.ponds where id=p_pond for update;
  if not found or not exists (select 1 from public.farms where id=v_pond.farm_id
    and owner_user_id=auth.uid() and archived_at is null) then
    raise exception 'Only the farm owner can manage cycle sharing' using errcode='42501';
  end if;
  if p_visibility is null or p_visibility not in ('PRIVATE','EVERYONE') then
    raise exception 'Choose Private or Everyone on BlueTrace' using errcode='22023';
  end if;
  select * into v_crop from public.pond_crop_cycles
    where pond_id=p_pond and closed_at is null for update;
  if not found or v_pond.status<>'ACTIVE' then
    raise exception 'Only a running cycle can be shared' using errcode='22023';
  end if;
  if p_visibility='PRIVATE' then
    update public.pond_cycle_shares set enabled=false,updated_at=clock_timestamp() where crop_id=v_crop.id;
  else
    update public.pond_cycle_shares set enabled=true,published_by=auth.uid(),updated_at=clock_timestamp()
      where crop_id=v_crop.id returning share_code into v_code;
    if not found then
      for v_attempt in 1..20 loop
        v_code:='';
        -- UUID v4 is cryptographically random. Its first six bytes do not
        -- contain the UUID version/variant bits. Reject biased byte values.
        while char_length(v_code)<6 loop
          v_bytes:=pg_catalog.uuid_send(pg_catalog.gen_random_uuid());
          for v_index in 0..5 loop
            v_byte:=get_byte(v_bytes,v_index);
            if v_byte<252 then
              v_code:=v_code||substr('0123456789abcdefghijklmnopqrstuvwxyz',1+v_byte%36,1);
            end if;
            exit when char_length(v_code)=6;
          end loop;
        end loop;
        insert into public.pond_cycle_shares(crop_id,share_code,enabled,published_by)
        values(v_crop.id,v_code,true,auth.uid()) on conflict do nothing;
        exit when found;
        v_code:=null;
      end loop;
      if v_code is null then raise exception 'Could not allocate a sharing code. Please try again.'; end if;
    end if;
  end if;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
  values(auth.uid(),'POND_CYCLE_SHARING_CHANGED','pond_crop_cycle',v_crop.id,
    jsonb_build_object('visibility',p_visibility));
  return public.get_pond_cycle_sharing(p_pond);
end $$;
revoke all on function public.set_pond_cycle_sharing(uuid,text) from public,anon,authenticated;
grant execute on function public.set_pond_cycle_sharing(uuid,text) to authenticated;

-- Sharing ends with the published crop, even if a legacy workflow reopens the
-- same row later. A subsequent crop always starts without a sharing record.
create or replace function public.revoke_closed_pond_cycle_sharing() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_table_name='pond_crop_cycles' then
    if new.closed_at is not null then
      update public.pond_cycle_shares set enabled=false,updated_at=clock_timestamp() where crop_id=new.id and enabled;
    end if;
  elsif new.status<>'ACTIVE' then
    update public.pond_cycle_shares s set enabled=false,updated_at=clock_timestamp()
    from public.pond_crop_cycles c where c.id=s.crop_id and c.pond_id=new.id and s.enabled;
  end if;
  return new;
end $$;
revoke all on function public.revoke_closed_pond_cycle_sharing() from public,anon,authenticated;
drop trigger if exists revoke_closed_pond_cycle_sharing on public.pond_crop_cycles;
create trigger revoke_closed_pond_cycle_sharing after update of closed_at on public.pond_crop_cycles
  for each row execute function public.revoke_closed_pond_cycle_sharing();
drop trigger if exists revoke_inactive_pond_sharing on public.ponds;
create trigger revoke_inactive_pond_sharing after update of status on public.ponds
  for each row execute function public.revoke_closed_pond_cycle_sharing();

create or replace function public.shared_pond_cycle_summary(p_code text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_result jsonb;
begin
  if not public.pond_share_active_user() then
    raise exception 'Sign in with an active BlueTrace account' using errcode='42501';
  end if;
  if p_code is null or p_code !~ '^[a-z0-9]{6}$' then return null; end if;
  select jsonb_build_object('share_code',s.share_code,
    'pond',public.pond_share_fields(to_jsonb(p),array[
      'id','name','species','status','area','area_unit','area_square_meters','depth','depth_unit','depth_meters',
      'stocking_date','culture_origin_date','purchased_pl','bonus_pl','total_stocked_pl','check_tray_count'
    ])||jsonb_build_object('doc',(now() at time zone f.timezone)::date-coalesce(c.culture_origin_date,c.stocking_date),
      'today_feed_kg',coalesce((select sum(e.quantity_kg) from public.pond_feed_entries e
        join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text
        where l.crop_id=c.id and e.pond_id=p.id and e.feed_date=(now() at time zone f.timezone)::date),0),
      'latest_count',cs.count_value,'count_age_days',(now() at time zone f.timezone)::date-cs.sample_date),
    'cycle',public.pond_share_fields(to_jsonb(c),array[
      'id','pond_id','species','stocking_date','culture_origin_date','effective_start_date','batch_month',
      'check_tray_count','cycle_number','registered_on','registration_kind','previous_feed_kg','previous_feed_through'
    ])||jsonb_build_object('pond_name',p.name,'total_seed',coalesce((
      select sum(st.total_pl) from public.pond_seed_stockings st where st.crop_id=c.id and st.pond_id=p.id
    ),0),'total_feed_kg',public.pond_cycle_history_feed_total(c.id)))
  into v_result
  from public.pond_cycle_shares s join public.pond_crop_cycles c on c.id=s.crop_id
  join public.ponds p on p.id=c.pond_id join public.farms f on f.id=p.farm_id
  join public.profiles owner_profile on owner_profile.id=f.owner_user_id and owner_profile.status='ACTIVE'
  left join lateral (select e.count_value,e.sample_date from public.count_samples e
    join public.pond_cycle_record_links l on l.source_table='count_samples' and l.record_id=e.id::text
    where l.crop_id=c.id and e.pond_id=p.id order by e.sample_date desc,e.id limit 1) cs on true
  where s.share_code=p_code and s.enabled and c.closed_at is null and p.status='ACTIVE'
    and f.archived_at is null and f.owner_user_id=s.published_by;
  return v_result;
end $$;
revoke all on function public.shared_pond_cycle_summary(text) from public,anon,authenticated;

create or replace function public.search_shared_pond_cycle(p_code text) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare v_result jsonb; v_code text:=lower(btrim(p_code));
begin
  if not public.consume_pond_share_lookup('SEARCH') then
    return jsonb_build_object('error','RATE_LIMITED');
  end if;
  v_result:=public.shared_pond_cycle_summary(v_code);
  if v_result is not null then
    insert into public.pond_share_successful_lookups(user_id,crop_id)
      values(auth.uid(),(v_result->'cycle'->>'id')::uuid) on conflict do nothing;
  end if;
  -- Misses must return normally: raising would roll back the rate counter.
  return v_result;
end $$;
revoke all on function public.search_shared_pond_cycle(text) from public,anon,authenticated;
grant execute on function public.search_shared_pond_cycle(text) to authenticated;

create or replace function public.get_shared_pond_cycle(p_code text) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare
  v_result jsonb; v_code text:=lower(btrim(p_code)); v_crop uuid; v_pond uuid;
  v_archive jsonb; v_feeds jsonb; v_apps jsonb; v_counts jsonb; v_feed_days jsonb; v_trays jsonb;
  v_water jsonb; v_micro jsonb; v_stock jsonb; v_harvest jsonb; v_transfers jsonb; v_insights jsonb;
begin
  if not public.consume_pond_share_lookup('DETAIL') then return jsonb_build_object('error','RATE_LIMITED'); end if;
  if not exists(select 1 from public.pond_share_successful_lookups v
    join public.pond_cycle_shares s on s.crop_id=v.crop_id
    where v.user_id=auth.uid() and s.share_code=v_code) then
    if not public.consume_pond_share_lookup('SEARCH') then return jsonb_build_object('error','RATE_LIMITED'); end if;
  end if;
  v_result:=public.shared_pond_cycle_summary(v_code);
  if v_result is null then return null; end if;
  v_crop:=(v_result->'cycle'->>'id')::uuid;
  v_pond:=(v_result->'pond'->>'id')::uuid;
  insert into public.pond_share_successful_lookups(user_id,crop_id)
    values(auth.uid(),v_crop) on conflict do nothing;

  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','feed_date','session_number','session_label','quantity_kg'
  ])||jsonb_build_object('crop_id',v_crop,'display_name_snapshot',l.display_name_snapshot)
    order by e.feed_date desc,e.session_number,e.id),'[]'::jsonb) into v_feeds
  from public.pond_feed_entries e join public.pond_cycle_record_links l
    on l.source_table='pond_feed_entries' and l.record_id=e.id::text
  where l.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','application_date','treatment_date','display_name_snapshot','quantity','unit','product_type'
  ])||jsonb_build_object('crop_id',v_crop,'category_snapshot',l.category_snapshot)
    order by coalesce(e.treatment_date,e.application_date::date) desc,e.id),'[]'::jsonb) into v_apps
  from public.pond_application_entries e join public.pond_cycle_record_links l
    on l.source_table='pond_application_entries' and l.record_id=e.id::text
  where l.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','sample_date','count_value','average_body_weight_g','sample_weight','sample_quantity'
  ])||jsonb_build_object('crop_id',v_crop) order by e.sample_date desc,e.id),'[]'::jsonb) into v_counts
  from public.count_samples e join public.pond_cycle_record_links l
    on l.source_table='count_samples' and l.record_id=e.id::text
  where l.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'pond_id','feed_date','feeding_time','fasting'
  ])||jsonb_build_object('crop_id',v_crop) order by e.feed_date desc),'[]'::jsonb) into v_feed_days
  from public.pond_feed_day_details e join public.pond_cycle_record_links l
    on l.source_table='pond_feed_day_details' and l.record_id=e.pond_id::text||':'||e.feed_date::text
  where l.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','crop_id','feeding_at','checking_at','feeding_date','feed_number','check_after_minutes','readings'
  ]) order by e.feeding_date desc,e.feed_number,e.id),'[]'::jsonb) into v_trays
  from public.pond_tray_checks e where e.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','crop_id','report_date','ph','ph_morning','ph_evening','dissolved_oxygen','salinity','temperature',
    'total_alkalinity','carbonates','bicarbonates','calcium','magnesium','total_hardness','potassium','sodium',
    'chloride','total_ammonia','ionised_ammonia','un_ionised_ammonia','nitrites','nitrates',
    'total_green_colonies','total_yellow_colonies','pond_area_acres','water_depth_feet','days_of_culture',
    'shrimp_distress','ammonia_basis','nitrite_basis'
  ]) order by e.report_date desc,e.id),'[]'::jsonb) into v_water
  from public.pond_water_reports e where e.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','crop_id','report_date','yellow_colonies','green_colonies','total_vibrio_count','total_bacteria_count'
  ]) order by e.report_date desc,e.id),'[]'::jsonb) into v_micro
  from public.pond_vibrio_reports e where e.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(public.pond_share_fields(to_jsonb(e),array[
    'id','pond_id','crop_id','stocking_date','purchased_pl','bonus_pl','total_pl','source_kind'
  ]) order by e.stocking_date,e.created_at,e.id),'[]'::jsonb) into v_stock
  from public.pond_seed_stockings e where e.crop_id=v_crop and e.pond_id=v_pond;
  select coalesce(jsonb_agg(row_data order by harvest_day desc,sort_id),'[]'::jsonb) into v_harvest from (
    select e.harvest_date harvest_day,e.id sort_id,public.pond_share_fields(to_jsonb(e),array[
      'id','pond_id','crop_id','harvest_date','is_partial','weight_kg','count_per_kg'
    ])||jsonb_build_object('source','QUICK_INPUT','status','RECORDED','revenue_excluded_from_estimate',false) row_data
    from public.pond_harvest_records e where e.crop_id=v_crop and e.pond_id=v_pond
    union all
    select h.harvest_date,h.id,jsonb_build_object('id',h.id,'pond_id',v_pond,'crop_id',v_crop,
      'harvest_date',h.harvest_date,'is_partial',false,'weight_kg',z.final_weight_kg,'count_per_kg',z.final_count,
      'source','DEAL_FINALIZATION','status',h.status,'revenue_excluded_from_estimate',exists(
        select 1 from public.pond_harvest_records q where q.crop_id=v_crop and q.pond_id=v_pond and q.harvest_date=h.harvest_date))
    from public.harvests h join public.harvest_finalizations z on z.harvest_id=h.id
    join public.pond_cycle_record_links l on l.source_table='harvests' and l.record_id=h.id::text
    where h.pond_id=v_pond and l.crop_id=v_crop and h.status='COMPLETED'
  ) records;
  select coalesce(jsonb_agg(jsonb_build_object('shift_date',t.shift_date,'pl_shifted',t.pl_shifted,
    'inherited_feed_kg',t.inherited_feed_kg,'other_pond_name','Another pond',
    'source_pond_id',case when t.source_crop_id=v_crop then v_pond end,
    'destination_pond_id',case when t.destination_crop_id=v_crop then v_pond end)
    order by t.shift_date desc,t.id),'[]'::jsonb) into v_transfers
  from public.pond_nursery_transfers t where t.source_crop_id=v_crop or t.destination_crop_id=v_crop;

  v_result:=jsonb_set(v_result,'{cycle}',v_result->'cycle'||jsonb_build_object(
    'total_harvest_kg',coalesce((select sum((e->>'weight_kg')::numeric) from jsonb_array_elements(v_harvest) e
      where not coalesce((e->>'revenue_excluded_from_estimate')::boolean,false)),0),
    'has_overlapping_harvests',exists(select 1 from jsonb_array_elements(v_harvest) e
      where (e->>'revenue_excluded_from_estimate')::boolean),
    'harvest_date',(select max(e->>'harvest_date') from jsonb_array_elements(v_harvest) e)));
  v_archive:=jsonb_build_object('cycle',v_result->'cycle','can_view_financials',false,
    'feeds',v_feeds,'applications',v_apps,'counts',v_counts,'feed_days',v_feed_days,'trays',v_trays,
    'water_reports',v_water,'microbiology_reports',v_micro,'stockings',v_stock,'harvests',v_harvest,
    'transfers',v_transfers);
  -- Never refresh/write biological snapshots while a visitor reads a pond.
  -- The selector checks observation revisions and current DOC/stock state;
  -- requiring the explicit crop identity also excludes legacy/stale snapshots.
  select public.pond_share_fields(to_jsonb(m),array[
    'calculated_at','average_daily_feed_kg','estimated_biomass_kg','estimated_population',
    'estimated_survival_percent','daily_growth_g','weekly_growth_g','fcr'
  ])||public.pond_share_fields(m.calculation_payload_json,array[
    'average_body_weight_g','feed_percent','count_sample_date'
  ])||jsonb_build_object('estimate_method',m.calculation_payload_json->'method',
    'estimate_basis_date',m.calculation_payload_json->'basis_date')
  into v_insights from public.pond_insights_selected_snapshot(v_pond) m
  where m.calculation_payload_json->>'crop_id'=v_crop::text;
  -- Recheck after the record queries so a revocation/closure that committed
  -- during this request cannot leave a successfully assembled response.
  if not public.pond_share_active_user() or not exists(
    select 1 from public.pond_cycle_shares s join public.pond_crop_cycles c on c.id=s.crop_id
    join public.ponds p on p.id=c.pond_id join public.farms f on f.id=p.farm_id
    join public.profiles owner_profile on owner_profile.id=f.owner_user_id and owner_profile.status='ACTIVE'
    where s.crop_id=v_crop and s.share_code=v_code and s.enabled and c.closed_at is null
      and p.status='ACTIVE' and f.archived_at is null and f.owner_user_id=s.published_by
  ) then return null; end if;
  return v_result||jsonb_build_object('archive',v_archive,'insights',v_insights);
end $$;
revoke all on function public.get_shared_pond_cycle(text) from public,anon,authenticated;
grant execute on function public.get_shared_pond_cycle(text) to authenticated;

notify pgrst,'reload schema';
commit;
