-- Owner-only edits keep observations and the original Store bill intact.
-- Stock changes append immutable, valued Store movements in the same transaction.
begin;

create table if not exists public.pond_cycle_edit_requests (
  id uuid primary key,
  pond_id uuid not null references public.ponds(id),
  crop_id uuid not null references public.pond_crop_cycles(id),
  entered_by uuid not null references public.profiles(id),
  request_payload jsonb not null,
  purchased_delta bigint not null,
  bonus_delta bigint not null,
  cost_delta numeric(24,2) not null default 0,
  before_json jsonb not null,
  after_json jsonb not null,
  created_at timestamptz not null default clock_timestamp()
);
create index if not exists pond_cycle_edits_crop on public.pond_cycle_edit_requests(crop_id);
alter table public.pond_cycle_edit_requests enable row level security;
revoke all on public.pond_cycle_edit_requests from public,anon,authenticated;
drop trigger if exists pond_cycle_edit_immutable on public.pond_cycle_edit_requests;
create trigger pond_cycle_edit_immutable before update or delete on public.pond_cycle_edit_requests
  for each row execute function public.prevent_store_pl_record_change();

alter table public.store_pl_records add column if not exists cycle_edit_request_id uuid
  references public.pond_cycle_edit_requests(id);
-- Returning an all-bonus remainder is valid; ordinary purchases still require
-- purchased PL in save_store_pl_record and in this constraint.
alter table public.store_pl_records drop constraint if exists store_pl_positive_quantity;
alter table public.store_pl_records add constraint store_pl_positive_quantity
  check(purchased_pl+bonus_pl>0 and (removing or purchased_pl>0 or cycle_edit_request_id is not null));

alter table public.manual_expenses add column if not exists cycle_edit_request_id uuid
  references public.pond_cycle_edit_requests(id);
alter table public.manual_expenses drop constraint if exists manual_expenses_amount_check;
alter table public.manual_expenses add constraint manual_expenses_amount_check
  check(amount>=0 or cycle_edit_request_id is not null);
create unique index if not exists manual_expenses_cycle_edit_request
  on public.manual_expenses(cycle_edit_request_id) where cycle_edit_request_id is not null;

create or replace function public.protect_store_pl_expense() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_valid boolean;
begin
  if tg_op<>'INSERT' and (old.store_pl_record_id is not null or old.cycle_edit_request_id is not null) then
    raise exception 'Store PL cost follows its saved stocking allocation and cannot be changed or deleted' using errcode='42501';
  end if;
  if tg_op='DELETE' then return old; end if;
  if new.crop_id is not null and not exists(select 1 from public.pond_crop_cycles c where c.id=new.crop_id and c.pond_id=new.pond_id) then
    raise exception 'Expense crop does not belong to this pond' using errcode='22023';
  end if;
  if new.cycle_edit_request_id is not null then
    select exists(select 1 from public.pond_cycle_edit_requests e
      join public.store_pl_records r on r.cycle_edit_request_id=e.id
      join public.store_pl_cost_movements m on m.store_pl_record_id=r.id
      where e.id=new.cycle_edit_request_id and e.crop_id=new.crop_id and e.pond_id=new.pond_id
        and e.entered_by=new.entered_by and new.entered_by=auth.uid()
        and new.store_pl_record_id=r.id and new.category='PL purchase' and new.currency='INR'
        and new.expense_date=r.record_date and new.amount=-m.cost_delta
        and new.amount=e.cost_delta) into v_valid;
    if not v_valid then raise exception 'Expense does not match its cycle PL adjustment' using errcode='22023'; end if;
  elsif new.store_pl_record_id is not null then
    select exists(select 1 from public.store_pl_records r
      join public.store_pl_cost_movements m on m.store_pl_record_id=r.id
      join public.pond_seed_stockings s on s.request_key=r.id and s.crop_id=new.crop_id
      join public.pond_crop_cycles c on c.id=s.crop_id
      join public.ponds p on p.id=c.pond_id
      where r.id=new.store_pl_record_id and r.removing and c.from_store
        and r.farm_id=p.farm_id and c.id=r.id and p.id=new.pond_id
        and r.purchased_pl=s.purchased_pl and r.bonus_pl=s.bonus_pl
        and new.expense_date=s.stocking_date and new.entered_by=r.entered_by
        and new.category='PL purchase' and new.currency='INR' and new.amount=-m.cost_delta)
      into v_valid;
    if not v_valid then raise exception 'Expense does not match the saved Store PL allocation' using errcode='22023'; end if;
  end if;
  return new;
end $$;

create or replace function public.get_pond_edit_context(p_pond uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare p public.ponds; c public.pond_crop_cycles; s public.pond_seed_stockings; reason text;
begin
  select * into p from public.ponds where id=p_pond;
  if p.id is null or not public.has_app_data_access() or not exists(
    select 1 from public.farms f where f.id=p.farm_id and f.owner_user_id=auth.uid() and f.archived_at is null) then
    raise exception 'Only the farm owner can edit this pond' using errcode='42501';
  end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  select * into s from public.pond_seed_stockings where crop_id=c.id order by created_at,id limit 1;
  if c.id is null or p.status<>'ACTIVE' then reason:='Start a running cycle before editing its details';
  elsif exists(select 1 from public.pond_nursery_transfers t where t.source_crop_id=c.id or t.destination_crop_id=c.id) then
    reason:='PL, stocking date and species are fixed after a nursery transfer to preserve transfer history';
  elsif s.seed_agreement_id is not null then
    reason:='PL, stocking date and species follow the confirmed hatchery allocation';
  elsif (select count(*) from public.pond_seed_stockings where crop_id=c.id)<>1 then
    reason:='The stocking records need reconciliation. Contact support before changing PL';
  end if;
  return jsonb_build_object('pond',to_jsonb(p),'cycle',case when c.id is null then null else to_jsonb(c) end,
    'stocking',case when s.id is null then null else to_jsonb(s)||jsonb_build_object(
      'purchased_pl',p.purchased_pl,'bonus_pl',p.bonus_pl,'total_pl',p.total_stocked_pl) end,
    'can_edit_stocking',reason is null,'stocking_locked_reason',reason,
    'can_edit_previous_feed',not exists(select 1 from public.pond_nursery_transfers t
      where t.source_crop_id=c.id or t.destination_crop_id=c.id),
    'store_balance',public.get_store_pl_balance(p.farm_id));
end $$;
revoke all on function public.get_pond_edit_context(uuid) from public,anon,authenticated;
grant execute on function public.get_pond_edit_context(uuid) to authenticated;

create or replace function public.edit_running_pond_cycle(
  p_pond_id uuid,p_crop_id uuid,p_request_id uuid,p_total_seed bigint,
  p_stocking_date date,p_batch_month date,p_check_trays integer,p_hatchery text,
  p_species public.species,p_previous_feed_kg numeric
) returns uuid language plpgsql security definer set search_path='' as $$
declare
  p public.ponds; c public.pond_crop_cycles; s public.pond_seed_stockings;
  prior public.pond_cycle_edit_requests; f uuid; payload jsonb; today date; tz text;
  delta bigint; purchased_delta bigint:=0; bonus_delta bigint:=0; new_purchased bigint; new_bonus bigint;
  available_p numeric; available_b numeric; allocation_cost numeric; cost_change numeric:=0;
  pool_quantity numeric; pool_cost numeric; return_cost numeric:=0; last_closed date; earliest date;
  before_state jsonb; after_state jsonb; immutable_stock boolean;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select farm_id into f from public.ponds where id=p_pond_id;
  -- All Store writers take this lock first. Recheck ownership while locking.
  perform 1 from public.farms where id=f and owner_user_id=auth.uid() and archived_at is null for update;
  if not found then raise exception 'Only the farm owner can edit this cycle' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  if p.farm_id is distinct from f then raise exception 'Pond details changed. Reopen Edit Cycle.' using errcode='40001'; end if;
  select * into c from public.pond_crop_cycles where id=p_crop_id and pond_id=p.id for update;
  if c.id is null then raise exception 'Cycle not found for this pond' using errcode='22023'; end if;
  payload:=jsonb_build_array(p_pond_id,p_crop_id,p_total_seed,p_stocking_date,p_batch_month,
    p_check_trays,btrim(p_hatchery),p_species,p_previous_feed_kg);
  if p_request_id is null then raise exception 'Reopen Edit Cycle and try again' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_id::text,0));
  select * into prior from public.pond_cycle_edit_requests where id=p_request_id;
  if found then
    if prior.entered_by is distinct from auth.uid() or prior.request_payload is distinct from payload then
      raise exception 'This edit request was already used with different details' using errcode='22023';
    end if;
    return prior.crop_id;
  end if;
  if c.closed_at is not null or p.status<>'ACTIVE' then
    raise exception 'Only a running cycle can be edited' using errcode='22023'; end if;
  select timezone,(now() at time zone timezone)::date into tz,today from public.farms where id=f;
  if p_total_seed is null or p_total_seed not between 1 and 1000000000
    or p_stocking_date is null or p_stocking_date<date '2015-01-01' or p_stocking_date>today
    or p_batch_month is null or extract(day from p_batch_month)<>1 or p_batch_month<date '2015-01-01'
    or extract(year from p_batch_month)>extract(year from today)+1
    or p_check_trays is null or p_check_trays not between 1 and 100
    or nullif(btrim(p_hatchery),'') is null or length(btrim(p_hatchery))>120 or p_species is null then
    raise exception 'Complete all cycle details with valid values' using errcode='22023'; end if;
  if p_previous_feed_kg is not null and (p_previous_feed_kg<0 or p_previous_feed_kg>999999999.999
      or p_previous_feed_kg<>round(p_previous_feed_kg,3)) then
    raise exception 'Previous feed must be non-negative kg with at most three decimals' using errcode='22023'; end if;
  -- Moving a date must never hide saved observations or cross another crop.
  if p_stocking_date is distinct from c.stocking_date then
    select max((closed_at at time zone tz)::date) into last_closed
      from public.pond_crop_cycles where pond_id=p.id and id<>c.id;
    if p_stocking_date<=last_closed then raise exception 'Stocking date must be after the previous cycle closed' using errcode='22023'; end if;
    select min(record_day) into earliest from (
      select e.feed_date as record_day from public.pond_feed_entries e join public.pond_cycle_record_links l
        on l.source_table='pond_feed_entries' and l.record_id=e.id::text where l.crop_id=c.id
      union all select e.sample_date from public.count_samples e join public.pond_cycle_record_links l
        on l.source_table='count_samples' and l.record_id=e.id::text where l.crop_id=c.id
      union all select coalesce(e.treatment_date,(e.application_date at time zone tz)::date)
        from public.pond_application_entries e join public.pond_cycle_record_links l
        on l.source_table='pond_application_entries' and l.record_id=e.id::text where l.crop_id=c.id
      union all select e.feed_date from public.pond_feed_day_details e join public.pond_cycle_record_links l
        on l.source_table='pond_feed_day_details' and l.record_id=e.pond_id::text||':'||e.feed_date::text where l.crop_id=c.id
      union all select feeding_date from public.pond_tray_checks where crop_id=c.id
      union all select report_date from public.pond_water_reports where crop_id=c.id
      union all select report_date from public.pond_vibrio_reports where crop_id=c.id
      union all select harvest_date from public.pond_harvest_records where crop_id=c.id
    ) records;
    if p_stocking_date>earliest then raise exception 'Stocking date cannot be after existing cycle observations' using errcode='22023'; end if;
    if c.previous_feed_kg is not null and p_stocking_date>c.previous_feed_through+1 then
      raise exception 'Stocking date cannot be after the previous-feed period' using errcode='22023'; end if;
  end if;
  if (select count(*) from public.pond_seed_stockings where crop_id=c.id)<>1 then
    raise exception 'This cycle has missing or multiple stocking records. Contact support for reconciliation.' using errcode='22023'; end if;
  select * into s from public.pond_seed_stockings where crop_id=c.id for update;
  immutable_stock:=s.seed_agreement_id is not null or exists(
    select 1 from public.pond_nursery_transfers t where t.source_crop_id=c.id or t.destination_crop_id=c.id);
  if immutable_stock and (p_total_seed<>p.total_stocked_pl or p_stocking_date<>c.stocking_date or p_species<>c.species) then
    raise exception 'PL, stocking date and species are fixed for hatchery allocations and nursery transfers' using errcode='22023'; end if;
  if p_previous_feed_kg is distinct from c.previous_feed_kg and exists(
      select 1 from public.pond_nursery_transfers t where t.source_crop_id=c.id or t.destination_crop_id=c.id) then
    raise exception 'Previous feed is fixed after a nursery transfer to preserve inherited feed history' using errcode='22023'; end if;
  if p_species<>c.species and (exists(select 1 from public.pond_cycle_record_links where crop_id=c.id
      and source_table in ('pond_feed_entries','pond_application_entries','count_samples','harvests'))
      or exists(select 1 from public.pond_harvest_records where crop_id=c.id)) then
    raise exception 'Species cannot change after feed, treatment, sampling or harvest records exist' using errcode='22023'; end if;
  delta:=p_total_seed-p.total_stocked_pl;
  new_purchased:=p.purchased_pl; new_bonus:=p.bonus_pl;
  before_state:=jsonb_build_object('cycle',to_jsonb(c),'purchased_pl',p.purchased_pl,'bonus_pl',p.bonus_pl);
  if delta<>0 then
    if c.from_store then
      -- The original removal and prior adjustments form this crop's carrying
      -- value. Returns restore that value, not today's unrelated Store price.
      select coalesce(-m.cost_delta,0)+coalesce((select sum(e.cost_delta)
        from public.pond_cycle_edit_requests e where e.crop_id=c.id),0) into allocation_cost
        from public.store_pl_cost_movements m where m.store_pl_record_id=c.id;
      if allocation_cost is null or allocation_cost<0 then
        raise exception 'The saved Store allocation needs reconciliation before changing PL' using errcode='22023'; end if;
      if delta>0 then
        select coalesce(sum(case when removing then -purchased_pl else purchased_pl end),0),
          coalesce(sum(case when removing then -bonus_pl else bonus_pl end),0)
          into available_p,available_b from public.store_pl_records where farm_id=f;
        if available_p<0 or available_b<0 or delta>available_p+available_b then
          raise exception 'Not enough PL in Store for this increase' using errcode='22023'; end if;
        bonus_delta:=floor(delta*available_b/(available_p+available_b))::bigint;
        purchased_delta:=delta-bonus_delta;
        select coalesce(sum(quantity_delta),0),coalesce(sum(cost_delta),0)
          into pool_quantity,pool_cost from public.store_pl_cost_movements where farm_id=f;
        if pool_quantity<delta or pool_cost<0 then raise exception 'Not enough valued PL in Store' using errcode='22023'; end if;
        cost_change:=case when delta=pool_quantity then pool_cost else round(pool_cost*delta/pool_quantity,2) end;
      else
        bonus_delta:=-floor((-delta)::numeric*p.bonus_pl/p.total_stocked_pl)::bigint;
        purchased_delta:=delta-bonus_delta;
        return_cost:=round(allocation_cost*(-delta)/p.total_stocked_pl,2);
        cost_change:=-return_cost;
      end if;
    else
      bonus_delta:=case when delta<0 then -floor((-delta)::numeric*p.bonus_pl/p.total_stocked_pl)::bigint else 0 end;
      purchased_delta:=delta-bonus_delta;
    end if;
    new_purchased:=p.purchased_pl+purchased_delta;new_bonus:=p.bonus_pl+bonus_delta;
  end if;
  after_state:=jsonb_build_object('purchased_pl',new_purchased,'bonus_pl',new_bonus,
    'stocking_date',p_stocking_date,'batch_month',p_batch_month,'check_tray_count',p_check_trays,
    'hatchery_name',btrim(p_hatchery),'species',p_species,'previous_feed_kg',p_previous_feed_kg);
  insert into public.pond_cycle_edit_requests(id,pond_id,crop_id,entered_by,request_payload,
    purchased_delta,bonus_delta,cost_delta,before_json,after_json)
    values(p_request_id,p.id,c.id,auth.uid(),payload,purchased_delta,bonus_delta,cost_change,before_state,after_state);
  if c.from_store and delta<>0 then
    if exists(select 1 from public.store_pl_records where id=p_request_id) then
      raise exception 'Request already used for another Store record' using errcode='22023'; end if;
    insert into public.store_pl_records(id,farm_id,record_date,removing,purchased_pl,bonus_pl,
      each_pl_price_rupees,total_pl_price,transportation_charges,entered_by,request_payload,cycle_edit_request_id)
      values(p_request_id,f,today,delta>0,abs(purchased_delta),abs(bonus_delta),0,
        return_cost,0,auth.uid(),payload,p_request_id);
    if (select -cost_delta from public.store_pl_cost_movements where store_pl_record_id=p_request_id) is distinct from cost_change then
      raise exception 'Store PL value changed. Reopen Edit Cycle.' using errcode='40001'; end if;
    insert into public.manual_expenses(id,pond_id,crop_id,store_pl_record_id,cycle_edit_request_id,
      expense_date,category,description,amount,entered_by)
      values(p_request_id,p.id,c.id,p_request_id,p_request_id,today,'PL purchase',
        case when delta>0 then 'Additional PL from Store' else 'PL returned to Store' end,cost_change,auth.uid());
  end if;
  update public.pond_crop_cycles set species=p_species,stocking_date=p_stocking_date,batch_month=p_batch_month,
    check_tray_count=p_check_trays,hatchery_name=btrim(p_hatchery),previous_feed_kg=p_previous_feed_kg,
    previous_feed_through=case when p_previous_feed_kg is null then null
      else coalesce(c.previous_feed_through,c.registered_on-1) end where id=c.id;
  -- Observation rows are deliberately untouched, including their tray arrays.
  update public.ponds set purchased_pl=new_purchased,bonus_pl=new_bonus,species=p_species,
    stocking_date=p_stocking_date,planned_stocking_date=p_stocking_date,planned_total_seed=p_total_seed,
    batch_month=p_batch_month,check_tray_count=p_check_trays,hatchery_name=btrim(p_hatchery) where id=p.id;
  if not immutable_stock then
    update public.pond_seed_stockings set purchased_pl=new_purchased,bonus_pl=new_bonus,
      stocking_date=p_stocking_date,supplier_name=btrim(p_hatchery) where id=s.id;
  end if;
  perform public.refresh_feed_derived_biomass(p.id);
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(),'CYCLE_EDITED','pond_crop_cycle',c.id,before_state,after_state);
  return c.id;
end $$;
revoke all on function public.edit_running_pond_cycle(uuid,uuid,uuid,bigint,date,date,integer,text,public.species,numeric) from public,anon,authenticated;
grant execute on function public.edit_running_pond_cycle(uuid,uuid,uuid,bigint,date,date,integer,text,public.species,numeric) to authenticated;

create or replace function public.edit_pond_details(
  p_pond_id uuid,p_name text,p_area numeric,p_area_unit text,p_depth numeric,p_depth_unit text,
  p_location_text text default null
) returns uuid language plpgsql security definer set search_path='' as $$
declare p public.ponds; f uuid;
begin
  select farm_id into f from public.ponds where id=p_pond_id;
  perform 1 from public.farms where id=f and owner_user_id=auth.uid() and archived_at is null for update;
  if not found or not public.has_app_data_access() then
    raise exception 'Only the farm owner can edit this pond' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  if p.farm_id is distinct from f then raise exception 'Pond details changed. Reopen Edit Pond.' using errcode='40001'; end if;
  if nullif(btrim(p_name),'') is null or length(btrim(p_name))>120
    or p_area is null or p_area<=0 or p_area<>trunc(p_area,2)
    or p_area_unit is null or p_area_unit not in ('acre','hectare')
    or p_depth is null or p_depth<=0 or p_depth_unit is null or p_depth_unit not in ('feet','meters')
    or (p_location_text is not null and length(btrim(p_location_text))>160) then
    raise exception 'Enter a pond name, valid size and depth with their units' using errcode='22023'; end if;
  update public.ponds set name=btrim(p_name),area=p_area,area_unit=p_area_unit,depth=p_depth,
    depth_unit=p_depth_unit,boundary_geojson=null,
    location_text=case when p_location_text is null then location_text else nullif(btrim(p_location_text),'') end where id=p.id;
  -- validate_pond_boundary derives m²/meters used by density and water volume.
  perform public.refresh_feed_derived_biomass(p.id);
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(),'POND_EDITED','pond',p.id,to_jsonb(p),
      (select to_jsonb(updated) from public.ponds updated where updated.id=p.id));
  return p.id;
end $$;
revoke all on function public.edit_pond_details(uuid,text,numeric,text,numeric,text,text) from public,anon,authenticated;
grant execute on function public.edit_pond_details(uuid,text,numeric,text,numeric,text,text) to authenticated;

-- A configuration change controls new observations. Corrections keep the
-- number of trays that was actually observed when that row was first saved.
create or replace function public.validate_feeding_tray_observation() returns trigger
language plpgsql security definer set search_path='' as $$
declare p public.ponds; c public.pond_crop_cycles; tz text; today date; trays integer;
begin
  select * into p from public.ponds where id=new.pond_id for update;
  if not found or not public.can_write_pond(p.id) or new.entered_by is distinct from auth.uid() then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if not found or p.status is distinct from 'ACTIVE' then raise exception 'Start a cycle before adding records' using errcode='22023'; end if;
  if tg_op='UPDATE' and (old.pond_id<>new.pond_id or old.crop_id<>c.id or old.feeding_date<>new.feeding_date or
      (old.feed_number<>new.feed_number and coalesce(current_setting('aqualedger.tray_selection_write',true),'')<>'yes')) then
    raise exception 'This observation belongs to another pond, day or crop' using errcode='22023'; end if;
  new.crop_id:=c.id;
  select timezone into tz from public.farms where id=p.farm_id;today:=(now() at time zone tz)::date;
  if new.feeding_at is not null then
    new.feeding_date:=(new.feeding_at at time zone tz)::date;
    if new.checking_at is null or new.checking_at>now() or new.checking_at<=new.feeding_at then
      raise exception 'Check the feeding and checking times' using errcode='22023'; end if;
  elsif new.checking_at is not null or new.check_after_minutes is null or new.check_after_minutes not in (60,75,90,105,120,135,150) then
    raise exception 'Choose a Check Tray Time from 1 hr to 2.30 hr' using errcode='22023'; end if;
  if new.feeding_date is null or new.feeding_date<c.stocking_date or new.feeding_date>today then
    raise exception 'Choose a date during the active cycle' using errcode='22023'; end if;
  if tg_op='INSERT' and new.feed_number is null then
    select coalesce(max(feed_number),0)+1 into new.feed_number from public.pond_tray_checks where pond_id=p.id and feeding_date=new.feeding_date;
  end if;
  if tg_op='UPDATE' then trays:=cardinality(old.readings);
  else
    -- The save APIs use INSERT ON CONFLICT, so the INSERT trigger runs
    -- before PostgreSQL reaches the UPDATE branch for an existing record.
    select cardinality(t.readings) into trays from public.pond_tray_checks t
      where t.id=new.id and t.pond_id=new.pond_id and t.crop_id=c.id and t.feeding_date=new.feeding_date;
    trays:=coalesce(trays,p.check_tray_count);
  end if;
  if new.feed_number is null or new.feed_number<1 or trays<1 or cardinality(new.readings)<>trays
    or array_ndims(new.readings) is distinct from 1 or array_position(new.readings,null) is not null
    or not (new.readings <@ array['EMPTY','FEW','LOT']::text[]) then
    raise exception 'Record exactly one result for every configured tray' using errcode='22023'; end if;
  new.updated_at:=clock_timestamp();return new;
end $$;
revoke all on function public.validate_feeding_tray_observation() from public,anon,authenticated;

-- Old 48-hour correction clients cannot bypass atomic Store accounting.
create or replace function public.correct_pond_stocking(
  p_stocking_id uuid,
  p_purchased bigint,
  p_bonus bigint,
  p_stocking_date date
) returns uuid language plpgsql security definer set search_path='' as $$
declare
  s public.pond_seed_stockings;
  p public.ponds;
  a public.seed_agreements;
  c public.pond_crop_cycles;
  used_p bigint;
  used_b bigint;
  v_today date;
  v_pond_id uuid;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select pond_id into v_pond_id from public.pond_seed_stockings where id=p_stocking_id;
  if not found then raise exception 'Stocking record not found'; end if;
  select * into p from public.ponds where id=v_pond_id for update;
  if not exists(select 1 from public.farms where id=p.farm_id and owner_user_id=auth.uid() and archived_at is null) then
    raise exception 'Only the farm owner can correct this stocking' using errcode='42501';
  end if;
  select * into s from public.pond_seed_stockings where id=p_stocking_id for update;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p.farm_id;
  if s.entered_by<>auth.uid() then raise exception 'Only the farmer who recorded this stocking can correct it' using errcode='42501'; end if;
  if s.created_at <= now() - interval '48 hours' then raise exception 'Stocking is locked after 48 hours'; end if;
  if p_purchased is null or p_bonus is null or p_purchased<0 or p_bonus<0
    or p_purchased>1000000000 or p_bonus>1000000000 or p_purchased+p_bonus<=0
    or p_stocking_date is null or p_stocking_date>v_today or p_stocking_date<'2015-01-01'::date then
    raise exception 'Check stocking quantities and date';
  end if;
  select * into c from public.pond_crop_cycles where id=s.crop_id for update;
  if not found or c.closed_at is not null or p.status<>'ACTIVE' then
    raise exception 'Only an active crop can be corrected' using errcode='22023'; end if;
  if c.from_store or exists(select 1 from public.pond_cycle_edit_requests where crop_id=c.id) then
    raise exception 'Use Edit Cycle to keep PL Store stock and its cost in sync' using errcode='22023'; end if;
  if exists(select 1 from public.pond_feed_entries where pond_id=p.id and feed_date<p_stocking_date)
    or exists(select 1 from public.count_samples where pond_id=p.id and sample_date<p_stocking_date)
    or exists(select 1 from public.pond_application_entries where pond_id=p.id and treatment_date<p_stocking_date)
    or exists(select 1 from public.pond_water_reports where crop_id=c.id and report_date<p_stocking_date)
    or exists(select 1 from public.pond_vibrio_reports where crop_id=c.id and report_date<p_stocking_date)
    or exists(select 1 from public.pond_harvest_records where crop_id=c.id and harvest_date<p_stocking_date)
    or exists(select 1 from public.pond_feed_day_details where pond_id=p.id and feed_date<p_stocking_date)
    or exists(select 1 from public.pond_tray_checks t join public.farms f on f.id=p.farm_id
      where t.crop_id=c.id and (t.feeding_at at time zone f.timezone)::date<p_stocking_date) then
    raise exception 'Stocking cannot be moved after existing pond records' using errcode='22023';
  end if;
  if s.seed_agreement_id is not null then
    select * into a from public.seed_agreements where id=s.seed_agreement_id for update;
    if not found or a.farmer_user_id<>auth.uid() or a.farm_id is distinct from p.farm_id or a.status<>'CONFIRMED' then
      raise exception 'Purchase details no longer match this stocking';
    end if;
    if p_stocking_date<a.purchase_date then raise exception 'Stocking date does not match the purchase'; end if;
    select coalesce(sum(purchased_pl),0),coalesce(sum(bonus_pl),0)
      into used_p,used_b from public.pond_seed_stockings
      where seed_agreement_id=a.id and id<>s.id;
    if used_p+p_purchased>a.purchased_seed then
      raise exception 'Only % purchased PL are available. Reduce another pond allocation first.', a.purchased_seed-used_p;
    end if;
    if used_b+p_bonus>a.bonus_seed then
      raise exception 'Only % bonus PL are available. Reduce another pond allocation first.', a.bonus_seed-used_b;
    end if;
  end if;
  update public.pond_seed_stockings
    set purchased_pl=p_purchased, bonus_pl=p_bonus, stocking_date=p_stocking_date
    where id=s.id;
  update public.pond_crop_cycles set stocking_date=p_stocking_date where id=c.id;
  update public.ponds set stocking_date=p_stocking_date, purchased_pl=p_purchased, bonus_pl=p_bonus where id=p.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'POND_STOCKING_CORRECTED','pond_seed_stocking',s.id,
      jsonb_build_object('pond_id',p.id,'agreement_id',s.seed_agreement_id,'purchased_pl',p_purchased,'bonus_pl',p_bonus));
  return s.id;
end $$;

-- Explicit crop-linked PL bills stay with the same crop if its stocking
-- date is corrected. Unlinked historical expenses retain their date rules.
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
        where f.pond_id = p_pond and f.inventory_product_id is not null and f.feed_date >= (select stocking_date from crop)
        and f.feed_date <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)) feed_amount,
      (select coalesce(sum(a.amount), 0) from public.pond_application_entries a
        where a.pond_id = p_pond and a.inventory_product_id is not null and coalesce(a.treatment_date,
          (a.application_date at time zone (select timezone from crop))::date) >= (select stocking_date from crop)
        and coalesce(a.treatment_date, (a.application_date at time zone (select timezone from crop))::date)
          <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)) application_amount
  ), expenses as (
    select coalesce(sum(e.amount), 0) other_amount,
      coalesce(sum(e.amount) filter (where lower(e.category) like '%transport%'), 0) transport_amount
    from public.manual_expenses e where e.pond_id = p_pond
      and (e.crop_id is null or e.crop_id=(select id from crop)) and (
      not exists (select 1 from crop) or
      (e.expense_date <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)
        and (e.crop_id=(select id from crop) or e.expense_date >= (select stocking_date from crop) or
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

create or replace function public.get_store_crop_report(p_crop uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.pond_crop_cycles; tz text; finish date; expenses jsonb; transfers jsonb;
  v_today date; v_pond_name text;
begin
 select * into c from public.pond_crop_cycles where id=p_crop;
 if c.id is null or not public.can_view_pond_financials(c.pond_id) then
   raise exception 'Financial access not granted' using errcode='42501'; end if;
 select f.timezone,p.name into tz,v_pond_name from public.ponds p join public.farms f on f.id=p.farm_id where p.id=c.pond_id;
 v_today:=(now() at time zone tz)::date;
 finish:=coalesce((c.closed_at at time zone tz)::date,v_today);
 select jsonb_build_object(
   'PL',coalesce(sum(e.amount) filter(where (lower(e.category) like '%pl purchase%' or lower(e.category) like '%seed%' or lower(e.category) like '%postlarv%') and lower(e.category) not like '%transport%'),0),
   'Transportation',coalesce(sum(e.amount) filter(where lower(e.category) like '%transport%'),0),
   'Other expenses',coalesce(sum(e.amount) filter(where lower(e.category) not like '%pl purchase%' and lower(e.category) not like '%seed%' and lower(e.category) not like '%postlarv%' and lower(e.category) not like '%transport%'),0))
 into expenses from public.manual_expenses e where e.pond_id=c.pond_id
   and (e.crop_id is null or e.crop_id=c.id) and e.expense_date<=finish
   and (e.crop_id=c.id or e.expense_date>=c.stocking_date or not exists(select 1 from public.pond_crop_cycles old where old.pond_id=c.pond_id and old.stocking_date<c.stocking_date));
 select jsonb_build_object(
   'Feed',coalesce(sum(case when a.destination_crop_id=c.id then a.feed_cost_rupees else -a.feed_cost_rupees end),0),
   'PL',coalesce(sum(case when a.destination_crop_id=c.id then a.pl_cost_rupees else -a.pl_cost_rupees end),0),
   'Transportation',coalesce(sum(case when a.destination_crop_id=c.id then a.transport_cost_rupees else -a.transport_cost_rupees end),0),
   'Treatments',coalesce(sum(case when a.destination_crop_id=c.id then a.application_cost_rupees else -a.application_cost_rupees end),0),
   'Other expenses',coalesce(sum(case when a.destination_crop_id=c.id then a.other_cost_rupees else -a.other_cost_rupees end),0))
 into transfers from public.pond_nursery_transfer_allocations a where a.source_crop_id=c.id or a.destination_crop_id=c.id;
 return jsonb_build_object('crop_id',c.id,'pond_name',v_pond_name,'stocking_date',c.stocking_date,
   'culture_origin_date',coalesce(c.culture_origin_date,c.stocking_date),'end_date',finish,
   'closed',c.closed_at is not null,'rows',public.get_inventory_crop_usage(c.id),
   'expenses',expenses,'transfers',transfers);
end $$;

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
  select coalesce(sum(e.quantity_kg), 0),
         coalesce(sum(e.cost_snapshot) filter (where e.inventory_product_id is not null), 0)
    into v_feed_kg, v_feed_cost
    from public.pond_feed_entries e
    join public.pond_cycle_record_links l
      on l.source_table='pond_feed_entries' and l.record_id=e.id::text
    where e.pond_id = v_source.id and l.crop_id=v_crop.id and e.feed_date <= p_shift_date
      and e.feed_date >= coalesce(v_source.nursery_effective_date,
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
    where pond_id = v_source.id and (crop_id is null or crop_id=v_crop.id) and (
      crop_id=v_crop.id or expense_date >= v_source.stocking_date or not exists (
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
  select v_application_cost + coalesce(sum(e.amount) filter (where e.inventory_product_id is not null), 0)
    into v_application_cost
    from public.pond_application_entries e
    join public.pond_cycle_record_links l
      on l.source_table='pond_application_entries' and l.record_id=e.id::text
    where e.pond_id = v_source.id and l.crop_id=v_crop.id and
      coalesce(e.treatment_date, (e.application_date at time zone v_timezone)::date) >= v_source.stocking_date and
      coalesce(e.treatment_date,
        (e.application_date at time zone v_timezone)::date) <= p_shift_date;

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
    'doc_on_shift_date', p_shift_date - v_origin,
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

notify pgrst,'reload schema';
commit;
