-- Quick Input keeps pond preparation separate from the authoritative stocking.
alter table public.ponds
  add column check_tray_count integer not null default 0 check (check_tray_count between 0 and 100),
  add column planned_total_seed bigint check (planned_total_seed between 1 and 1000000000),
  add column planned_stocking_date date,
  add column hatchery_name text check (length(hatchery_name) between 1 and 120);

create function public.start_quick_cycle(p_pond_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare p public.ponds;
begin
  select * into p from public.ponds where id=p_pond_id for update;
  if not found or not exists(select 1 from public.farms f where f.id=p.farm_id and f.owner_user_id=auth.uid() and f.archived_at is null) then
    raise exception 'Only the farm owner can start this cycle' using errcode='42501';
  end if;
  if p.status <> 'ACTIVE' then raise exception 'This pond is closed'; end if;
  -- Retrying after a successful start is harmless.
  if exists(select 1 from public.pond_seed_stockings where request_key=p.id and pond_id=p.id) then return; end if;
  if p.planned_total_seed is null or p.planned_stocking_date is null or
      nullif(trim(p.hatchery_name),'') is null or p.check_tray_count < 1 then
    raise exception 'Complete the pond setup before starting a cycle';
  end if;
  -- The user supplies a combined seed total. No purchase or bonus split is
  -- inferred, and entering a hatchery name does not imply verified provenance.
  perform public.record_pond_stocking(p.id,null,p.hatchery_name,p.species,
    p.planned_total_seed,0,p.planned_stocking_date,p.id);
end $$;

create or replace function public.record_feed(
  p_pond_id uuid,
  p_feed_date date,
  p_session_number integer,
  p_feed_product_id uuid,
  p_quantity_kg numeric,
  p_session_label text default null,
  p_idempotency_key uuid default gen_random_uuid()
) returns public.pond_feed_entries language plpgsql security definer set search_path=public as $$
declare v_entry public.pond_feed_entries; v_price numeric; v_existing public.pond_feed_entries; v_today date;
begin
  if not public.can_write_pond(p_pond_id) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  -- Match the date shown on the farm calendar, including around UTC midnight.
  select (now() at time zone f.timezone)::date into v_today
    from public.ponds p join public.farms f on f.id=p.farm_id where p.id=p_pond_id;
  perform 1 from public.ponds where id=p_pond_id for update;
  if p_feed_date > v_today then raise exception 'Feed date cannot be in the future'; end if;
  if p_session_number <= 0 or p_quantity_kg <= 0 then raise exception 'Session and quantity must be positive'; end if;

  select * into v_existing from public.pond_feed_entries
    where pond_id=p_pond_id and feed_date=p_feed_date and session_number=p_session_number for update;
  if found and v_existing.created_at <= now() - interval '48 hours' then
    raise exception 'Feed entry is locked after 48 hours';
  end if;
  if not found and p_feed_date < v_today then
    raise exception 'New feed sessions can only be added on their feeding day';
  end if;

  if found and v_existing.feed_product_id=p_feed_product_id then
    v_price := v_existing.unit_price_snapshot;
  else
    select fp.price_per_kg into v_price
    from public.feed_prices fp
    where fp.feed_product_id=p_feed_product_id
      and fp.effective_from <= (p_feed_date::timestamp + interval '23 hours 59 minutes 59 seconds')
      and (fp.effective_to is null or fp.effective_to > p_feed_date::timestamp)
    order by fp.effective_from desc limit 1;
    if v_price is null then raise exception 'No effective feed price exists for this product/date'; end if;
  end if;

  insert into public.pond_feed_entries(
    pond_id,feed_date,session_number,session_label,feed_product_id,quantity_kg,unit_price_snapshot,entered_by,client_idempotency_key
  ) values(
    p_pond_id,p_feed_date,p_session_number,p_session_label,p_feed_product_id,p_quantity_kg,v_price,auth.uid(),p_idempotency_key
  ) on conflict(pond_id,feed_date,session_number) do update set
    session_label=coalesce(excluded.session_label,pond_feed_entries.session_label),
    feed_product_id=excluded.feed_product_id,
    quantity_kg=excluded.quantity_kg,
    unit_price_snapshot=v_price,
    entered_by=auth.uid(),
    updated_at=now()
  returning * into v_entry;

  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),case when v_existing.id is null then 'FEED_RECORDED' else 'FEED_CORRECTED' end,'pond_feed_entry',v_entry.id,to_jsonb(v_entry));
  return v_entry;
end $$;

-- Store only the unallocated remainder as session 5. Existing metric, history,
-- and financial queries can continue to sum pond_feed_entries exactly once.
create function public.record_daily_feed(p_pond_id uuid,p_feed_date date,
  p_feed_product_id uuid,p_sessions numeric[],p_total numeric)
returns void language plpgsql security definer set search_path = public as $$
declare p public.ponds; amounts numeric[]; i integer; old public.pond_feed_entries; v_today date;
begin
  if not public.can_write_pond(p_pond_id) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p.farm_id;
  if p.status <> 'ACTIVE' or p.stocking_date is null or p.total_stocked_pl <= 0 then raise exception 'Start a cycle before recording feed'; end if;
  if p_feed_date is null or p_feed_date < p.stocking_date or p_feed_date > v_today then raise exception 'Choose a feeding date during the active cycle'; end if;
  if p_total is null or p_total <= 0 or p_total > 999999999 or p_total <> round(p_total,3)
      or array_length(p_sessions,1) is distinct from 4 or array_ndims(p_sessions) is distinct from 1
      or array_lower(p_sessions,1) is distinct from 1 then raise exception 'Enter four optional sessions and a positive daily total'; end if;
  if exists(select 1 from unnest(p_sessions) q where q is null or q < 0 or q > 999999999 or q <> round(q,3)) then
    raise exception 'Invalid feed quantity'; end if;
  if not exists(select 1 from public.feed_products where id=p_feed_product_id and active) then raise exception 'Choose an active feed product'; end if;
  amounts := p_sessions || (p_total-(select sum(q) from unnest(p_sessions) q));
  if amounts[5] < 0 then raise exception 'Total day feed cannot be less than Feed 1–4'; end if;
  perform 1 from public.pond_feed_entries where pond_id=p_pond_id and feed_date=p_feed_date for update;
  if exists(select 1 from public.pond_feed_entries where pond_id=p_pond_id and feed_date=p_feed_date and created_at <= now()-interval '48 hours') then
    raise exception 'Feed entry is locked after 48 hours'; end if;
  if (select count(distinct feed_product_id) from public.pond_feed_entries where pond_id=p_pond_id and feed_date=p_feed_date)>1
      or exists(select 1 from public.pond_feed_entries where pond_id=p_pond_id and feed_date=p_feed_date
        and session_number>4 and not (session_number=5 and session_label is not distinct from 'Daily balance')) then
    raise exception 'Use Daily records to edit this day with multiple products or extra sessions'; end if;
  -- All changes are one transaction, including existing price/correction rules.
  for old in select * from public.pond_feed_entries where pond_id=p_pond_id and feed_date=p_feed_date loop
    if amounts[old.session_number]=0 then perform public.delete_feed(p_pond_id,p_feed_date,old.session_number); end if;
  end loop;
  for i in 1..5 loop
    if amounts[i]>0 then
      perform public.record_feed(p_pond_id,p_feed_date,i,p_feed_product_id,amounts[i],
        case when i=5 then 'Daily balance' else 'Feed '||i end);
    end if;
  end loop;
end $$;

create table public.pond_tray_checks (
  id uuid primary key default gen_random_uuid(),
  pond_id uuid not null references public.ponds(id),
  crop_id uuid not null references public.pond_crop_cycles(id),
  feeding_at timestamptz not null, checking_at timestamptz not null,
  readings text[] not null,
  entered_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  check (checking_at>feeding_at),
  check (cardinality(readings) between 1 and 100),
  check (readings <@ array['EMPTY','FEW','LOT']::text[])
);
create table public.pond_water_reports (
  id uuid primary key default gen_random_uuid(),
  pond_id uuid not null references public.ponds(id),
  crop_id uuid not null references public.pond_crop_cycles(id),
  report_date date not null,
  ph numeric not null check (ph between 0 and 14),
  dissolved_oxygen numeric not null check (dissolved_oxygen between 0 and 30),
  salinity numeric not null check (salinity between 0 and 100),
  temperature numeric not null check (temperature between 0 and 60),
  notes text not null default '',
  entered_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);
-- Farmer harvest observations are separate from buyer deal reconciliation.
create table public.pond_harvest_records (
  id uuid primary key default gen_random_uuid(),
  pond_id uuid not null references public.ponds(id),
  crop_id uuid not null references public.pond_crop_cycles(id),
  harvest_date date not null, is_partial boolean not null,
  weight_kg numeric(12,3) not null check (weight_kg>0 and weight_kg<'Infinity'::numeric),
  count_per_kg numeric(10,2) not null check (count_per_kg>0 and count_per_kg<'Infinity'::numeric),
  notes text not null default '',
  entered_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now()
);

create function public.validate_quick_record()
returns trigger language plpgsql security definer set search_path = '' as $$
declare p public.ponds; c public.pond_crop_cycles; v_day date; v_today date; v_tz text;
begin
  select * into p from public.ponds where id=new.pond_id for share;
  if not found or not public.can_write_pond(p.id) or new.entered_by is distinct from auth.uid() then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if not found or p.status<>'ACTIVE' then raise exception 'Start a cycle before adding records'; end if;
  new.crop_id := c.id;
  select timezone into v_tz from public.farms where id=p.farm_id;
  v_today := (now() at time zone v_tz)::date;
  if tg_table_name='pond_tray_checks' then
    if cardinality(new.readings)<>p.check_tray_count or array_position(new.readings,null) is not null
        or array_ndims(new.readings) is distinct from 1 then
      raise exception 'Record exactly one result for every configured tray'; end if;
    if new.checking_at>now() then raise exception 'Checking time cannot be in the future'; end if;
    v_day := (new.feeding_at at time zone v_tz)::date;
  elsif tg_table_name='pond_water_reports' then v_day:=new.report_date;
  else v_day:=new.harvest_date;
  end if;
  if v_day<c.stocking_date or v_day>v_today then raise exception 'Choose a date during the active cycle'; end if;
  return new;
end $$;

do $$ declare t text; begin
  foreach t in array array['pond_tray_checks','pond_water_reports','pond_harvest_records'] loop
    execute format('alter table public.%I enable row level security',t);
    execute format('revoke all on public.%I from anon,authenticated',t);
    execute format('grant select,insert on public.%I to authenticated',t);
    execute format('create policy quick_read on public.%I for select to authenticated using(public.can_access_pond(pond_id) or public.is_platform_admin())',t);
    execute format('create policy quick_insert on public.%I for insert to authenticated with check(public.can_write_pond(pond_id) and entered_by=auth.uid())',t);
    execute format('create trigger validate_quick_record before insert on public.%I for each row execute function public.validate_quick_record()',t);
    execute format('create index on public.%I(pond_id,created_at desc)',t);
  end loop;
end $$;

create function public.close_pond_cycle(p_pond_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare p public.ponds; c public.pond_crop_cycles;
begin
  select * into p from public.ponds where id=p_pond_id for update;
  if not found or not exists(select 1 from public.farms where id=p.farm_id and owner_user_id=auth.uid() and archived_at is null) then
    raise exception 'Only the farm owner can close this cycle' using errcode='42501'; end if;
  if p.status='CLOSED' then return; end if;
  if exists(select 1 from public.buyer_deals where pond_id=p.id and status in ('REQUESTED','CONFIRMED','HARVESTING','RECONCILIATION','DISPUTED')) then
    raise exception 'Complete or withdraw the active buyer deal before closing this cycle'; end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null for update;
  if not found then raise exception 'This pond has no active cycle'; end if;
  update public.pond_crop_cycles set closed_at=now() where id=c.id;
  update public.ponds set status='CLOSED',closed_at=now() where id=p.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'CYCLE_CLOSED','pond_crop_cycle',c.id,jsonb_build_object('pond_id',p.id));
end $$;

-- Older screens also respect cycle closure.
create or replace function public.require_stocked_pond_operation()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  perform 1 from public.ponds p where p.id=new.pond_id and p.status='ACTIVE'
      and p.stocking_date is not null and p.total_stocked_pl>0 for share;
  if not found then
    raise exception 'Start an active cycle before adding pond records' using errcode='23514'; end if;
  return new;
end $$;
create trigger require_stocking_for_count before insert or update on public.count_samples
  for each row execute function public.require_stocked_pond_operation();

revoke all on function public.start_quick_cycle(uuid),public.record_daily_feed(uuid,date,uuid,numeric[],numeric),
  public.close_pond_cycle(uuid),public.validate_quick_record() from public,anon;
grant execute on function public.start_quick_cycle(uuid),public.record_daily_feed(uuid,date,uuid,numeric[],numeric),
  public.close_pond_cycle(uuid) to authenticated;
