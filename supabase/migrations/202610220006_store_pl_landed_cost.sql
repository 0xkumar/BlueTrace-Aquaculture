-- PL carrying cost includes purchase price and transportation, spread across
-- all purchased and bonus PL. Store removals and pond stocking consume the
-- current weighted-average value, rounded once to paise; draining stock takes
-- the exact remaining value. Entered removal prices never revalue the pool.
begin;

-- Block concurrent ledger inserts while first installing/replaying valuations.
lock table public.store_pl_records in share row exclusive mode;
create table if not exists public.store_pl_cost_movements (
  store_pl_record_id uuid primary key references public.store_pl_records(id),
  farm_id uuid not null references public.farms(id),
  quantity_delta bigint not null check(quantity_delta<>0),
  cost_delta numeric(24,2) not null,
  created_at timestamptz not null default clock_timestamp(),
  check((quantity_delta>0 and cost_delta>=0) or (quantity_delta<0 and cost_delta<=0))
);
create index if not exists store_pl_cost_movements_farm on public.store_pl_cost_movements(farm_id);
alter table public.store_pl_cost_movements enable row level security;
revoke all on public.store_pl_cost_movements from public,anon,authenticated;
drop trigger if exists store_pl_cost_movement_immutable on public.store_pl_cost_movements;
create trigger store_pl_cost_movement_immutable before update or delete on public.store_pl_cost_movements
  for each row execute function public.prevent_store_pl_record_change();

-- This private marker distinguishes aggregate removal requests from old
-- Purchased/Bonus removals and crop allocations sharing the same UUID space.
create table if not exists public.store_pl_removal_requests (
  store_pl_record_id uuid primary key references public.store_pl_records(id),
  request_payload jsonb not null
);
alter table public.store_pl_removal_requests enable row level security;
revoke all on public.store_pl_removal_requests from public,anon,authenticated;
drop trigger if exists store_pl_removal_request_immutable on public.store_pl_removal_requests;
create trigger store_pl_removal_request_immutable before update or delete on public.store_pl_removal_requests
  for each row execute function public.prevent_store_pl_record_change();

-- Existing 1.5.97 quantities and user-entered bills remain immutable. Replay
-- their actual save order, not a backdated reporting date. Each farm is either
-- fully valued in this transaction or not valued at all; reruns keep snapshots.
do $$
declare f uuid; r public.store_pl_records; v_quantity numeric; v_cost numeric; v_removed numeric;
begin
  for f in select distinct farm_id from public.store_pl_records loop
    if exists(select 1 from public.store_pl_cost_movements where farm_id=f) then
      if exists(select 1 from public.store_pl_records s where s.farm_id=f
        and not exists(select 1 from public.store_pl_cost_movements m where m.store_pl_record_id=s.id)) then
        raise exception 'Incomplete PL valuation for farm %. Contact support before retrying this update.',f;
      end if;
      continue;
    end if;
    v_quantity:=0; v_cost:=0;
    for r in select * from public.store_pl_records where farm_id=f order by created_at,id loop
      if r.removing then
        if r.total_pl>v_quantity or v_quantity<=0 then
          raise exception 'PL Store history exceeds its available quantity for farm %',f;
        end if;
        v_removed:=case when r.total_pl=v_quantity then v_cost else round(v_cost*r.total_pl/v_quantity,2) end;
        insert into public.store_pl_cost_movements(store_pl_record_id,farm_id,quantity_delta,cost_delta)
          values(r.id,f,-r.total_pl,-v_removed);
        v_quantity:=v_quantity-r.total_pl; v_cost:=v_cost-v_removed;
      else
        insert into public.store_pl_cost_movements(store_pl_record_id,farm_id,quantity_delta,cost_delta)
          values(r.id,f,r.total_pl,r.total_pl_price+r.transportation_charges);
        v_quantity:=v_quantity+r.total_pl; v_cost:=v_cost+r.total_pl_price+r.transportation_charges;
      end if;
    end loop;
  end loop;
end $$;

create or replace function public.capture_store_pl_cost() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_quantity numeric; v_cost numeric; v_removed numeric;
begin
  -- Writers already hold this lock. Taking it here also makes the invariant
  -- explicit for trusted server-side inserts outside the public save RPC.
  perform 1 from public.farms where id=new.farm_id for update;
  select coalesce(sum(quantity_delta),0),coalesce(sum(cost_delta),0)
    into v_quantity,v_cost from public.store_pl_cost_movements where farm_id=new.farm_id;
  if new.removing then
    if new.total_pl>v_quantity or v_quantity<=0 or v_cost<0 then
      raise exception 'Not enough PL stock for this removal' using errcode='22023';
    end if;
    v_removed:=case when new.total_pl=v_quantity then v_cost else round(v_cost*new.total_pl/v_quantity,2) end;
    insert into public.store_pl_cost_movements(store_pl_record_id,farm_id,quantity_delta,cost_delta)
      values(new.id,new.farm_id,-new.total_pl,-v_removed);
  else
    insert into public.store_pl_cost_movements(store_pl_record_id,farm_id,quantity_delta,cost_delta)
      values(new.id,new.farm_id,new.total_pl,new.total_pl_price+new.transportation_charges);
  end if;
  return new;
end $$;
revoke all on function public.capture_store_pl_cost() from public,anon,authenticated;
drop trigger if exists capture_store_pl_cost on public.store_pl_records;
create trigger capture_store_pl_cost after insert on public.store_pl_records
  for each row execute function public.capture_store_pl_cost();

create or replace function public.remove_store_pl_record(
  p_request uuid,p_farm uuid,p_date date,p_quantity bigint,p_each_price numeric,p_total_price numeric
) returns uuid language plpgsql security definer set search_path='' as $$
declare v_old public.store_pl_records; v_payload jsonb; v_saved_payload jsonb;
  v_purchased numeric; v_bonus numeric; v_remove_bonus bigint;
begin
  if not public.owns_inventory_farm(p_farm) then
    raise exception 'Only the farm owner can remove PL stock' using errcode='42501';
  end if;
  perform 1 from public.farms where id=p_farm for update;
  v_payload:=jsonb_build_array(p_farm,p_date,p_quantity,p_each_price,p_total_price);
  select * into v_old from public.store_pl_records where id=p_request;
  if found then
    select request_payload into v_saved_payload from public.store_pl_removal_requests where store_pl_record_id=p_request;
    if v_old.entered_by is distinct from auth.uid() or v_saved_payload is distinct from v_payload then
      raise exception 'This PL request was already saved with different details. Reopen Manage Item for a new record.' using errcode='22023';
    end if;
    return p_request;
  end if;
  if p_request is null or p_quantity is null or p_quantity not between 1 and 1000000000
    or p_each_price is null or p_each_price not between 0 and 9999999999.999999
    or p_each_price<>round(p_each_price,6)
    or p_total_price is null or p_total_price not between 0 and 9999999999.99
    or p_total_price<>round(p_total_price,2) or p_total_price<>round(p_quantity*p_each_price,2) then
    raise exception 'Enter valid PL to remove and a matching calculated total price' using errcode='22023';
  end if;
  select coalesce(sum(case when removing then -purchased_pl else purchased_pl end),0),
    coalesce(sum(case when removing then -bonus_pl else bonus_pl end),0)
    into v_purchased,v_bonus from public.store_pl_records where farm_id=p_farm;
  if v_purchased<0 or v_bonus<0 or p_quantity>v_purchased+v_bonus then
    raise exception 'Not enough PL stock. Check the available PL balance.' using errcode='22023';
  end if;
  v_remove_bonus:=floor(p_quantity*v_bonus/(v_purchased+v_bonus))::bigint;
  perform public.save_store_pl_record(p_request,p_farm,p_date,true,
    p_quantity-v_remove_bonus,v_remove_bonus,p_each_price,p_total_price,0);
  insert into public.store_pl_removal_requests(store_pl_record_id,request_payload) values(p_request,v_payload);
  return p_request;
end $$;
revoke all on function public.remove_store_pl_record(uuid,uuid,date,bigint,numeric,numeric) from public,anon,authenticated;
grant execute on function public.remove_store_pl_record(uuid,uuid,date,bigint,numeric,numeric) to authenticated;

-- Source-linked expenses retain crop identity in addition to the reporting
-- date. Their cost is one PL amount, already inclusive of transportation.
alter table public.manual_expenses
  add column if not exists crop_id uuid references public.pond_crop_cycles(id),
  add column if not exists store_pl_record_id uuid references public.store_pl_records(id);
create unique index if not exists manual_expenses_store_pl_record on public.manual_expenses(store_pl_record_id)
  where store_pl_record_id is not null;

create or replace function public.protect_store_pl_expense() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_valid boolean;
begin
  if tg_op<>'INSERT' and old.store_pl_record_id is not null then
    raise exception 'Store PL cost follows its saved stocking allocation and cannot be changed or deleted' using errcode='42501';
  end if;
  if tg_op='DELETE' then return old; end if;
  if new.crop_id is not null and not exists(select 1 from public.pond_crop_cycles c where c.id=new.crop_id and c.pond_id=new.pond_id) then
    raise exception 'Expense crop does not belong to this pond' using errcode='22023';
  end if;
  if new.store_pl_record_id is not null then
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
revoke all on function public.protect_store_pl_expense() from public,anon,authenticated;
drop trigger if exists protect_store_pl_expense on public.manual_expenses;
create trigger protect_store_pl_expense before insert or update or delete on public.manual_expenses
  for each row execute function public.protect_store_pl_expense();

create or replace function public.attach_store_pl_stocking_cost() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_from_store boolean; v_farm uuid; v_record public.store_pl_records; v_cost numeric;
begin
  select c.from_store,p.farm_id into v_from_store,v_farm from public.pond_crop_cycles c
    join public.ponds p on p.id=c.pond_id where c.id=new.crop_id;
  if not found or not v_from_store or new.request_key is distinct from new.crop_id then return new; end if;
  select * into v_record from public.store_pl_records where id=new.request_key;
  select -cost_delta into v_cost from public.store_pl_cost_movements where store_pl_record_id=new.request_key;
  if v_record.id is null or not v_record.removing or v_record.farm_id<>v_farm
    or v_record.purchased_pl<>new.purchased_pl or v_record.bonus_pl<>new.bonus_pl
    or v_record.record_date<>new.stocking_date or v_record.entered_by<>new.entered_by or v_cost is null then
    raise exception 'Stocking cost does not match its Store PL allocation' using errcode='22023';
  end if;
  insert into public.manual_expenses(id,pond_id,crop_id,store_pl_record_id,expense_date,category,description,amount,entered_by)
    values(new.request_key,new.pond_id,new.crop_id,new.request_key,new.stocking_date,'PL purchase',
      'PL from Store, including transportation',v_cost,new.entered_by);
  return new;
end $$;
revoke all on function public.attach_store_pl_stocking_cost() from public,anon,authenticated;
drop trigger if exists attach_store_pl_stocking_cost on public.pond_seed_stockings;
create trigger attach_store_pl_stocking_cost after insert on public.pond_seed_stockings
  for each row execute function public.attach_store_pl_stocking_cost();

-- If a 1.5.98 Store-backed crop already exists, value it from the same immutable
-- replay once. This is normally empty for the 1.5.97 upgrade path.
insert into public.manual_expenses(id,pond_id,crop_id,store_pl_record_id,expense_date,category,description,amount,entered_by)
select s.request_key,s.pond_id,s.crop_id,s.request_key,s.stocking_date,'PL purchase',
  'PL from Store, including transportation',-m.cost_delta,s.entered_by
from public.pond_seed_stockings s join public.pond_crop_cycles c on c.id=s.crop_id
join public.store_pl_records r on r.id=s.request_key
join public.store_pl_cost_movements m on m.store_pl_record_id=r.id
where c.from_store and c.id=s.request_key and r.removing and r.purchased_pl=s.purchased_pl
  and r.bonus_pl=s.bonus_pl and not exists(select 1 from public.manual_expenses e where e.store_pl_record_id=r.id);

-- Keep current crop reports and nursery transfers on the same cost basis.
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
        where f.pond_id = p_pond and f.feed_date >= (select stocking_date from crop)
        and f.feed_date <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)) feed_amount,
      (select coalesce(sum(a.amount), 0) from public.pond_application_entries a
        where a.pond_id = p_pond and coalesce(a.treatment_date,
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
        and (e.expense_date >= (select stocking_date from crop) or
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
  select coalesce(sum(quantity_kg), 0), coalesce(sum(cost_snapshot), 0)
    into v_feed_kg, v_feed_cost
    from public.pond_feed_entries
    where pond_id = v_source.id and feed_date <= p_shift_date
      and feed_date >= coalesce(v_source.nursery_effective_date,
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
      expense_date >= v_source.stocking_date or not exists (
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
  select v_application_cost + coalesce(sum(amount), 0)
    into v_application_cost
    from public.pond_application_entries
    where pond_id = v_source.id and
      coalesce(treatment_date, (application_date at time zone v_timezone)::date) >= v_source.stocking_date and
      coalesce(treatment_date,
        (application_date at time zone v_timezone)::date) <= p_shift_date;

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
   and (e.expense_date>=c.stocking_date or not exists(select 1 from public.pond_crop_cycles old where old.pond_id=c.pond_id and old.stocking_date<c.stocking_date));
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

notify pgrst,'reload schema';
commit;
