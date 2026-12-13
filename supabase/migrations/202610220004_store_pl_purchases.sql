-- PL Store balances are independent of hatchery agreements and pond stocking.
-- Each request adds an immutable purchase/removal entry; retries never change it.
begin;

create table if not exists public.store_pl_records (
  id uuid primary key,
  farm_id uuid not null references public.farms(id),
  record_date date not null check(record_date>=date '2000-01-01'),
  removing boolean not null,
  purchased_pl bigint not null check(purchased_pl between 0 and 999999999),
  bonus_pl bigint not null check(bonus_pl between 0 and 999999999),
  total_pl bigint generated always as (purchased_pl+bonus_pl) stored,
  each_pl_price_rupees numeric(16,6) not null check(each_pl_price_rupees between 0 and 9999999999.999999),
  total_pl_price numeric(14,2) not null check(total_pl_price between 0 and 9999999999.99),
  transportation_charges numeric(14,2) not null check(transportation_charges between 0 and 9999999999.99),
  entered_by uuid not null references public.profiles(id),
  created_at timestamptz not null default clock_timestamp(),
  request_payload jsonb not null,
  constraint store_pl_positive_quantity check(purchased_pl+bonus_pl>0 and (removing or purchased_pl>0))
);
create index if not exists store_pl_records_farm on public.store_pl_records(farm_id,created_at,id);
alter table public.store_pl_records enable row level security;
drop policy if exists store_pl_records_read on public.store_pl_records;
create policy store_pl_records_read on public.store_pl_records for select to authenticated
  using(public.is_farm_member(farm_id));
-- Quantity access follows the existing Store member permission. Prices and the
-- original request are never exposed by the quantity-only Store balance API.
revoke all on public.store_pl_records from public,anon,authenticated;
grant select(id,farm_id,record_date,removing,purchased_pl,bonus_pl,total_pl,entered_by,created_at)
  on public.store_pl_records to authenticated;

create or replace function public.prevent_store_pl_record_change() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  raise exception 'PL Store records cannot be changed or deleted. Save a new addition or removal.' using errcode='42501';
end $$;
revoke all on function public.prevent_store_pl_record_change() from public,anon,authenticated;
drop trigger if exists store_pl_record_immutable on public.store_pl_records;
create trigger store_pl_record_immutable before update or delete on public.store_pl_records
  for each row execute function public.prevent_store_pl_record_change();

create or replace function public.get_store_pl_balance(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_purchased numeric; v_bonus numeric;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Farm access not granted' using errcode='42501';
  end if;
  select coalesce(sum(case when removing then -purchased_pl else purchased_pl end),0),
    coalesce(sum(case when removing then -bonus_pl else bonus_pl end),0)
    into v_purchased,v_bonus from public.store_pl_records where farm_id=p_farm;
  return jsonb_build_object('purchased_pl',v_purchased,'bonus_pl',v_bonus,'total_pl',v_purchased+v_bonus);
end $$;
revoke all on function public.get_store_pl_balance(uuid) from public,anon,authenticated;
grant execute on function public.get_store_pl_balance(uuid) to authenticated;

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
    or p_purchased not between 0 and 999999999 or p_bonus not between 0 and 999999999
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

notify pgrst,'reload schema';
commit;
