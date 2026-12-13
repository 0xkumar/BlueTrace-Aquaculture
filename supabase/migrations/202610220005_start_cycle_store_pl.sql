-- Compact Start Cycle: explicit source, atomic PL Store allocation and
-- manual tray counts. Existing crops and legacy outside-Store support are preserved.
begin;
alter table public.pond_crop_cycles
  add column if not exists from_store boolean not null default false;

-- The cycle total historically permits one billion PL. Keep that exact
-- boundary representable in an immutable Store transfer as well.
alter table public.store_pl_records drop constraint if exists store_pl_records_purchased_pl_check;
alter table public.store_pl_records add constraint store_pl_records_purchased_pl_check
  check(purchased_pl between 0 and 1000000000);
alter table public.store_pl_records drop constraint if exists store_pl_records_bonus_pl_check;
alter table public.store_pl_records add constraint store_pl_records_bonus_pl_check
  check(bonus_pl between 0 and 1000000000);

create or replace function public.save_store_pl_record(p_request uuid,p_farm uuid,p_date date,p_removing boolean,
  p_purchased bigint,p_bonus bigint,p_each_price numeric,p_total_price numeric,p_transport numeric) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_old public.store_pl_records; v_payload jsonb; v_today date;
  v_purchased numeric; v_bonus numeric;
begin
  if p_removing is null then raise exception 'Choose Add to Store or Remove From Store' using errcode='22023'; end if;
  -- Authorize before looking up an old request, including exact retries.
  if p_removing then
    if not public.owns_inventory_farm(p_farm) then
      raise exception 'Only the farm owner can remove PL stock' using errcode='42501';
    end if;
  elsif not public.can_add_store_stock(p_farm) then
    raise exception 'Store write access not granted' using errcode='42501';
  end if;
  -- A single farm lock serializes additions/removals and duplicate requests.
  -- In particular, two removals cannot both spend the same available PL.
  perform 1 from public.farms where id=p_farm for update;
  v_payload:=jsonb_build_array(p_farm,p_date,p_removing,p_purchased,p_bonus,p_each_price,p_total_price,p_transport);
  select * into v_old from public.store_pl_records where id=p_request;
  if found then
    if v_old.entered_by is distinct from auth.uid() or v_old.request_payload is distinct from v_payload then
      raise exception 'This PL request was already saved with different details. Reopen Manage Item for a new record.' using errcode='22023';
    end if;
    return v_old.id;
  end if;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p_farm;
  if p_date is null or p_date<date '2000-01-01' or p_date>v_today then
    raise exception 'Choose a Store date up to today' using errcode='22023';
  end if;
  if p_request is null or p_purchased is null or p_bonus is null
    or p_purchased not between 0 and 1000000000 or p_bonus not between 0 and 1000000000
    or p_purchased::numeric+p_bonus<=0 or (not p_removing and p_purchased=0) then
    raise exception 'Enter whole PL quantities greater than zero. An addition must include Purchased PL.' using errcode='22023';
  end if;
  if p_each_price is null or p_each_price not between 0 and 9999999999.999999
    or p_each_price<>round(p_each_price,6)
    or p_total_price is null or p_total_price not between 0 and 9999999999.99
    or p_total_price<>round(p_total_price,2)
    or p_transport is null or p_transport not between 0 and 9999999999.99
    or p_transport<>round(p_transport,2) then
    raise exception 'Check the PL price and transportation charges. Use up to 6 decimals for each PL price and 2 for totals.' using errcode='22023';
  end if;
  if p_removing then
    select coalesce(sum(case when removing then -purchased_pl else purchased_pl end),0),
      coalesce(sum(case when removing then -bonus_pl else bonus_pl end),0)
      into v_purchased,v_bonus from public.store_pl_records where farm_id=p_farm;
    if p_purchased>v_purchased or p_bonus>v_bonus then
      raise exception 'Not enough PL stock. Check the Purchased PL and Bonus PL balances.' using errcode='22023';
    end if;
  end if;
  -- Total price is intentionally a saved user-editable amount, independent of
  -- quantity and unit price. Transportation stays a separate amount.
  insert into public.store_pl_records(id,farm_id,record_date,removing,purchased_pl,bonus_pl,
    each_pl_price_rupees,total_pl_price,transportation_charges,entered_by,request_payload)
  values(p_request,p_farm,p_date,p_removing,p_purchased,p_bonus,p_each_price,p_total_price,p_transport,auth.uid(),v_payload);
  return p_request;
end $$;
revoke all on function public.save_store_pl_record(uuid,uuid,date,boolean,bigint,bigint,numeric,numeric,numeric) from public,anon,authenticated;
grant execute on function public.save_store_pl_record(uuid,uuid,date,boolean,bigint,bigint,numeric,numeric,numeric) to authenticated;


create or replace function public.start_pond_cycle(
  p_pond_id uuid, p_request_id uuid, p_total_seed bigint,
  p_stocking_date date, p_batch_month date, p_check_trays integer,
  p_hatchery text, p_species public.species, p_previous_feed_kg numeric, p_from_store boolean
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_pond public.ponds;
  v_crop public.pond_crop_cycles;
  v_stock public.pond_seed_stockings;
  v_today date;
  v_last_closed date;
  v_farm uuid;
  v_available_purchased numeric;
  v_available_bonus numeric;
  v_purchased bigint;
  v_bonus bigint;
  v_removal public.store_pl_records;
begin
  if not public.has_app_data_access() then
    raise exception 'Active farm access required' using errcode = '42501';
  end if;
  -- Lock the farm before the pond, matching the PL Store writer. Two ponds
  -- cannot both consume the same balance, or race a manual PL removal.
  select * into v_pond from public.ponds where id = p_pond_id;
  if not found or not exists (
    select 1 from public.farms f where f.id = v_pond.farm_id
      and f.owner_user_id = auth.uid() and f.archived_at is null
  ) then
    raise exception 'Only the farm owner can start this cycle' using errcode = '42501';
  end if;
  v_farm := v_pond.farm_id;
  perform 1 from public.farms where id = v_farm and owner_user_id = auth.uid()
    and archived_at is null for update;
  if not found then
    raise exception 'Only the farm owner can start this cycle' using errcode = '42501';
  end if;
  select * into v_pond from public.ponds where id = p_pond_id for update;
  if not found or v_pond.farm_id is distinct from v_farm then
    raise exception 'Pond details changed. Reopen Start Cycle.' using errcode = '22023';
  end if;
  select (now() at time zone f.timezone)::date into v_today
    from public.farms f where f.id = v_pond.farm_id;
  if p_request_id is null or p_total_seed is null or p_total_seed < 1 or
     p_total_seed > 1000000000 or p_stocking_date is null or
     p_stocking_date < '2015-01-01' or p_stocking_date > v_today or
     p_batch_month is null or extract(day from p_batch_month) <> 1 or
     p_batch_month < '2015-01-01' or
     extract(year from p_batch_month) > extract(year from v_today) + 1 or
     p_check_trays is null or p_check_trays not between 1 and 100 or
     nullif(btrim(p_hatchery), '') is null or length(btrim(p_hatchery)) > 120 or
     p_species is null or p_species <> 'VANNAMEI' or p_from_store is null then
    raise exception 'Complete all cycle details with valid values' using errcode = '22023';
  end if;
  if p_previous_feed_kg is not null and (p_previous_feed_kg<0 or p_previous_feed_kg>999999999.999 or p_previous_feed_kg<>round(p_previous_feed_kg,3)) then
    raise exception 'Previous feed must be non-negative kg with at most three decimals' using errcode='22023';
  end if;
  -- Retry identity belongs to the crop, allowing later crops in the same pond.
  select * into v_crop from public.pond_crop_cycles where id = p_request_id;
  if found then
    select * into v_stock from public.pond_seed_stockings
      where crop_id = v_crop.id and request_key = p_request_id;
    if v_crop.pond_id <> p_pond_id or v_crop.species <> p_species or
       v_crop.stocking_date <> p_stocking_date or
       v_crop.previous_feed_kg is distinct from p_previous_feed_kg or
       v_crop.batch_month is distinct from p_batch_month or
       v_crop.check_tray_count is distinct from p_check_trays or
       v_crop.hatchery_name is distinct from btrim(p_hatchery) or
       v_crop.from_store is distinct from p_from_store or
       v_stock.id is null or v_stock.purchased_pl + v_stock.bonus_pl <> p_total_seed or
       v_stock.stocking_date <> p_stocking_date or
       v_stock.supplier_name is distinct from btrim(p_hatchery) or
       v_stock.seed_agreement_id is not null or
       v_stock.entered_by <> auth.uid() then
      raise exception 'Request already used with different details' using errcode = '22023';
    end if;
    if p_from_store then
      select * into v_removal from public.store_pl_records where id = p_request_id;
      if v_removal.id is null or not v_removal.removing or v_removal.farm_id <> v_farm or
         v_removal.entered_by <> auth.uid() or v_removal.record_date <> p_stocking_date or
         v_removal.purchased_pl <> v_stock.purchased_pl or v_removal.bonus_pl <> v_stock.bonus_pl then
        raise exception 'The saved Store allocation does not match this cycle' using errcode = '22023';
      end if;
    elsif v_stock.bonus_pl <> 0 then
      raise exception 'Request already used with different details' using errcode = '22023';
    end if;
    return v_crop.id;
  end if;
  if v_today-p_stocking_date>=2 and p_previous_feed_kg is null then
    raise exception 'Enter previous total feed for the running crop (zero if none)' using errcode='22023';
  end if;
  if exists (select 1 from public.pond_crop_cycles
      where pond_id = p_pond_id and closed_at is null) or
     (v_pond.status = 'ACTIVE' and v_pond.stocking_date is not null
       and v_pond.total_stocked_pl > 0) then
    raise exception 'This pond already has a running cycle' using errcode = '22023';
  end if;
  select max((c.closed_at at time zone f.timezone)::date) into v_last_closed
    from public.pond_crop_cycles c join public.farms f on f.id = v_pond.farm_id
    where c.pond_id = p_pond_id;
  if v_last_closed is not null and p_stocking_date <= v_last_closed then
    raise exception 'Stocking date must be after the previous cycle closed' using errcode = '22023';
  end if;
  v_purchased := p_total_seed;
  v_bonus := 0;
  if p_from_store then
    -- A manual removal request cannot be reused as a new crop allocation.
    -- Successful crop retries were handled above before checking balance.
    if exists(select 1 from public.store_pl_records where id = p_request_id) then
      raise exception 'Request already used for another PL Store record' using errcode = '22023';
    end if;
    select coalesce(sum(case when removing then -purchased_pl else purchased_pl end), 0),
      coalesce(sum(case when removing then -bonus_pl else bonus_pl end), 0)
      into v_available_purchased, v_available_bonus
      from public.store_pl_records where farm_id = v_farm;
    if v_available_purchased < 0 or v_available_bonus < 0 or
       p_total_seed > v_available_purchased + v_available_bonus then
      raise exception 'Not enough PL in Store for this stocking quantity' using errcode = '22023';
    end if;
    -- Preserve the purchased/bonus mix while keeping whole PL. The remainder
    -- belongs to purchased PL; no hatchery agreement or price is inferred.
    v_bonus := floor(p_total_seed * v_available_bonus /
      (v_available_purchased + v_available_bonus))::bigint;
    v_purchased := p_total_seed - v_bonus;
    perform public.save_store_pl_record(p_request_id, v_farm, p_stocking_date,
      true, v_purchased, v_bonus, 0, 0, 0);
  end if;
  -- Old records stay intact. Only the pond's current-cycle summary changes.
  update public.ponds set status = 'ACTIVE', closed_at = null,
    stocking_date = null, purchased_pl = 0, bonus_pl = 0,
    culture_origin_date = null, nursery_effective_date = null,
    species = p_species, planned_total_seed = p_total_seed,
    planned_stocking_date = p_stocking_date, check_tray_count = p_check_trays,
    hatchery_name = btrim(p_hatchery), batch_month = p_batch_month
    where id = p_pond_id;
  insert into public.pond_crop_cycles(
    id, pond_id, species, stocking_date, batch_month, check_tray_count, hatchery_name, previous_feed_kg, from_store
  ) values (
    p_request_id, p_pond_id, p_species, p_stocking_date,
    p_batch_month, p_check_trays, btrim(p_hatchery), p_previous_feed_kg, p_from_store
  );
  perform public.record_pond_stocking(p_pond_id, null, btrim(p_hatchery),
    p_species, v_purchased, v_bonus, p_stocking_date, p_request_id);
  -- Hide stale metrics from the previous crop until fresh measurements exist.
  insert into public.pond_metric_snapshots(pond_id, calculated_at, calculation_payload_json)
    values(p_pond_id, clock_timestamp(), jsonb_build_object(
      'method', 'NEW_CYCLE', 'crop_id', p_request_id));
  perform public.refresh_feed_derived_biomass(p_pond_id);
  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, after_json)
    values(auth.uid(), 'CYCLE_STARTED', 'pond_crop_cycle', p_request_id,
      jsonb_build_object('pond_id', p_pond_id, 'batch_month', p_batch_month,
        'from_store', p_from_store, 'purchased_pl', v_purchased, 'bonus_pl', v_bonus));
  return p_request_id;
end $$;
revoke all on function public.start_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species,numeric,boolean) from public,anon;
grant execute on function public.start_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species,numeric,boolean) to authenticated;

-- Older apps retain their existing outside-Store API and species support.
-- They cannot reinterpret a new Store-backed request as outside stocking.
create or replace function public.create_pond_cycle(
  p_pond_id uuid, p_request_id uuid, p_total_seed bigint,
  p_stocking_date date, p_batch_month date, p_check_trays integer,
  p_hatchery text, p_species public.species, p_previous_feed_kg numeric default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_pond public.ponds;
  v_crop public.pond_crop_cycles;
  v_stock public.pond_seed_stockings;
  v_today date;
  v_last_closed date;
begin
  if not public.has_app_data_access() then
    raise exception 'Active farm access required' using errcode = '42501';
  end if;
  select * into v_pond from public.ponds where id = p_pond_id for update;
  if not found or not exists (
    select 1 from public.farms f where f.id = v_pond.farm_id
      and f.owner_user_id = auth.uid() and f.archived_at is null
  ) then
    raise exception 'Only the farm owner can start this cycle' using errcode = '42501';
  end if;
  select (now() at time zone f.timezone)::date into v_today
    from public.farms f where f.id = v_pond.farm_id;
  if p_request_id is null or p_total_seed is null or p_total_seed < 1 or
     p_total_seed > 1000000000 or p_stocking_date is null or
     p_stocking_date < '2015-01-01' or p_stocking_date > v_today or
     p_batch_month is null or extract(day from p_batch_month) <> 1 or
     p_batch_month < '2015-01-01' or
     extract(year from p_batch_month) > extract(year from v_today) + 1 or
     p_check_trays is null or p_check_trays not between 1 and 100 or
     nullif(btrim(p_hatchery), '') is null or length(btrim(p_hatchery)) > 120 or
     p_species is null then
    raise exception 'Complete all cycle details with valid values' using errcode = '22023';
  end if;
  if p_previous_feed_kg is not null and (p_previous_feed_kg<0 or p_previous_feed_kg>999999999.999 or p_previous_feed_kg<>round(p_previous_feed_kg,3)) then
    raise exception 'Previous feed must be non-negative kg with at most three decimals' using errcode='22023';
  end if;
  -- Retry identity belongs to the crop, allowing later crops in the same pond.
  select * into v_crop from public.pond_crop_cycles where id = p_request_id;
  if found then
    select * into v_stock from public.pond_seed_stockings
      where crop_id = v_crop.id and request_key = p_request_id;
    if v_crop.pond_id <> p_pond_id or v_crop.species <> p_species or
       v_crop.stocking_date <> p_stocking_date or
       v_crop.previous_feed_kg is distinct from p_previous_feed_kg or
       v_crop.batch_month is distinct from p_batch_month or
       v_crop.check_tray_count is distinct from p_check_trays or
       v_crop.hatchery_name is distinct from btrim(p_hatchery) or
       v_crop.from_store or
       v_stock.id is null or v_stock.purchased_pl <> p_total_seed or
       v_stock.entered_by <> auth.uid() then
      raise exception 'Request already used with different details' using errcode = '22023';
    end if;
    return v_crop.id;
  end if;
  if v_today-p_stocking_date>=2 and p_previous_feed_kg is null then
    raise exception 'Enter previous total feed for the running crop (zero if none)' using errcode='22023';
  end if;
  if exists (select 1 from public.pond_crop_cycles
      where pond_id = p_pond_id and closed_at is null) or
     (v_pond.status = 'ACTIVE' and v_pond.stocking_date is not null
       and v_pond.total_stocked_pl > 0) then
    raise exception 'This pond already has a running cycle' using errcode = '22023';
  end if;
  select max((c.closed_at at time zone f.timezone)::date) into v_last_closed
    from public.pond_crop_cycles c join public.farms f on f.id = v_pond.farm_id
    where c.pond_id = p_pond_id;
  if v_last_closed is not null and p_stocking_date <= v_last_closed then
    raise exception 'Stocking date must be after the previous cycle closed' using errcode = '22023';
  end if;
  -- Old records stay intact. Only the pond's current-cycle summary changes.
  update public.ponds set status = 'ACTIVE', closed_at = null,
    stocking_date = null, purchased_pl = 0, bonus_pl = 0,
    culture_origin_date = null, nursery_effective_date = null,
    species = p_species, planned_total_seed = p_total_seed,
    planned_stocking_date = p_stocking_date, check_tray_count = p_check_trays,
    hatchery_name = btrim(p_hatchery), batch_month = p_batch_month
    where id = p_pond_id;
  insert into public.pond_crop_cycles(
    id, pond_id, species, stocking_date, batch_month, check_tray_count, hatchery_name, previous_feed_kg
  ) values (
    p_request_id, p_pond_id, p_species, p_stocking_date,
    p_batch_month, p_check_trays, btrim(p_hatchery), p_previous_feed_kg
  );
  perform public.record_pond_stocking(p_pond_id, null, btrim(p_hatchery),
    p_species, p_total_seed, 0, p_stocking_date, p_request_id);
  -- Hide stale metrics from the previous crop until fresh measurements exist.
  insert into public.pond_metric_snapshots(pond_id, calculated_at, calculation_payload_json)
    values(p_pond_id, clock_timestamp(), jsonb_build_object(
      'method', 'NEW_CYCLE', 'crop_id', p_request_id));
  perform public.refresh_feed_derived_biomass(p_pond_id);
  insert into public.audit_logs(actor_user_id, action, entity_type, entity_id, after_json)
    values(auth.uid(), 'CYCLE_STARTED', 'pond_crop_cycle', p_request_id,
      jsonb_build_object('pond_id', p_pond_id, 'batch_month', p_batch_month));
  return p_request_id;
end $$;
revoke all on function public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species,numeric) from public,anon;
grant execute on function public.create_pond_cycle(uuid,uuid,bigint,date,date,integer,text,public.species,numeric) to authenticated;

notify pgrst,'reload schema';
commit;
