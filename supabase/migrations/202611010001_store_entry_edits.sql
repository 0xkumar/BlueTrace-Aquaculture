-- Corrections keep receipt identity and existing pond allocations. Requests are
-- idempotent and revisions prevent a stale screen overwriting a newer edit.
begin;

alter table public.inventory_receipts
  add column if not exists revision bigint not null default 0,
  add column if not exists edited_quantity numeric(14,3),
  add column if not exists edited_unit text,
  add column if not exists frozen_unit_cost numeric(30,12);
alter table public.inventory_removals add column if not exists revision bigint not null default 0,
  add column if not exists edited_quantity numeric(14,3), add column if not exists edited_unit text,
  add column if not exists stock_snapshot_at timestamptz;
alter table public.inventory_removals alter column created_at set default clock_timestamp();
-- Old defaults captured transaction start before waiting for stock locks. An
-- adjustment necessarily happened after its latest original supplying lot.
update public.inventory_removals m set stock_snapshot_at=greatest(m.created_at,
  (select max(r.received_at)+interval '1 microsecond' from public.inventory_removal_allocations a
    join public.inventory_receipts r on r.id=a.receipt_id where a.removal_id=m.id))
  where m.stock_snapshot_at is null;
alter table public.inventory_removals alter column stock_snapshot_at set default clock_timestamp();
alter table public.inventory_removals alter column stock_snapshot_at set not null;
alter table public.store_pl_records add column if not exists revision bigint not null default 0,
  add column if not exists frozen_landed_unit_cost numeric(30,12);

create table if not exists public.store_entry_edit_requests (
  id uuid primary key,
  farm_id uuid not null references public.farms(id),
  entry_id uuid not null,
  entered_by uuid not null references public.profiles(id),
  payload jsonb not null,
  previous_value jsonb not null,
  created_at timestamptz not null default clock_timestamp()
);
alter table public.store_entry_edit_requests enable row level security;
revoke all on public.store_entry_edit_requests from public,anon,authenticated;

-- Reprice the derived monetary shares through a nursery-transfer graph. The
-- original dates, shrimp counts and biological feed kilograms remain unchanged.
create or replace function public.reconcile_store_costs_after_reprice(
  p_crop uuid,p_seen uuid[] default '{}'::uuid[]
) returns void language plpgsql security definer set search_path='' as $$
declare
  c public.pond_crop_cycles;
  t public.pond_nursery_transfers;
  tz text;
  incoming record;
  direct record;
  v_feed numeric;
  v_apps numeric;
  v_pl numeric;
  v_transport numeric;
  v_other numeric;
  v_ratio numeric;
  v_changed uuid;
begin
  if p_crop is null then return; end if;
  if p_crop=any(p_seen) then
    raise exception 'The saved nursery transfers contain a cycle. Contact support before correcting prices' using errcode='22023';
  end if;
  select * into c from public.pond_crop_cycles where id=p_crop;
  if c.id is null then return; end if;
  select f.timezone into tz from public.ponds p join public.farms f on f.id=p.farm_id where p.id=c.pond_id;
  select coalesce(sum(a.feed_cost_rupees),0) feed,coalesce(sum(a.application_cost_rupees),0) apps,
    coalesce(sum(a.pl_cost_rupees),0) pl,coalesce(sum(a.transport_cost_rupees),0) transport,
    coalesce(sum(a.other_cost_rupees),0) other
    into incoming from public.pond_nursery_transfer_allocations a where a.destination_crop_id=p_crop;
  for t in select * from public.pond_nursery_transfers
    where source_crop_id=p_crop order by shift_date,created_at,id for update
  loop
    select coalesce(sum(e.cost_snapshot),0) into v_feed from public.pond_feed_entries e
      join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text
      where e.pond_id=c.pond_id and l.crop_id=p_crop and e.feed_date<=t.shift_date
        and e.inventory_product_id is not null;
    select coalesce(sum(e.amount),0) into v_apps from public.pond_application_entries e
      join public.pond_cycle_record_links l on l.source_table='pond_application_entries' and l.record_id=e.id::text
      where e.pond_id=c.pond_id and l.crop_id=p_crop
        and coalesce(e.treatment_date,(e.application_date at time zone tz)::date)<=t.shift_date
        and e.inventory_product_id is not null;
    select coalesce(sum(e.amount) filter(where lower(e.category) like '%pl purchase%' or lower(e.category) like '%seed%'),0) pl,
      coalesce(sum(e.amount) filter(where lower(e.category) like '%transport%'),0) transport,
      coalesce(sum(e.amount) filter(where lower(e.category) not like '%pl purchase%'
        and lower(e.category) not like '%seed%' and lower(e.category) not like '%transport%'),0) other
      into direct from public.manual_expenses e
      join public.pond_cycle_record_links l on l.source_table='manual_expenses' and l.record_id=e.id::text
      where e.pond_id=c.pond_id and l.crop_id=p_crop and
        (e.expense_date<=t.shift_date or e.description in (
          'Total PL price entered during pond creation',
          'Transportation and other expenses entered during pond creation',
          'Total PL price for pond setup',
          'Transportation and other expenses for pond setup'));
    v_ratio:=t.pl_shifted::numeric/t.source_original_stocked_pl;
    v_feed:=round((v_feed+incoming.feed)*v_ratio,2);
    v_apps:=round((v_apps+incoming.apps)*v_ratio,2);
    v_pl:=round((direct.pl+incoming.pl)*v_ratio,2);
    v_transport:=round((direct.transport+incoming.transport)*v_ratio,2);
    v_other:=round((direct.other+incoming.other)*v_ratio,2);
    if least(v_feed,v_apps,v_pl,v_transport,v_other)<0 then
      raise exception 'This correction would create a negative carried nursery cost. Contact support' using errcode='22023';
    end if;
    v_changed:=null;
    update public.pond_nursery_transfer_allocations a set
      feed_cost_rupees=v_feed,application_cost_rupees=v_apps,pl_cost_rupees=v_pl,
      transport_cost_rupees=v_transport,other_cost_rupees=v_other
      where a.transfer_id=t.id and (a.feed_cost_rupees,a.application_cost_rupees,
        a.pl_cost_rupees,a.transport_cost_rupees,a.other_cost_rupees)
        is distinct from (v_feed,v_apps,v_pl,v_transport,v_other)
      returning a.transfer_id into v_changed;
    if v_changed is not null then
      perform public.reconcile_store_costs_after_reprice(t.destination_crop_id,p_seen||p_crop);
    end if;
  end loop;
end $$;
revoke all on function public.reconcile_store_costs_after_reprice(uuid,uuid[]) from public,anon,authenticated;

-- Resolve an unused receipt's corrected product with the same canonical
-- identity and validation rules as a new Store purchase.
create or replace function public.resolve_store_edit_product(p_farm uuid,p_product jsonb,p_unit text)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_category text:=p_product->>'category'; v_name text; v_brand text; v_code text; v_legacy integer;
  v_weight numeric; v_package text; v_unit text; v_feed uuid; v_id uuid;
begin
  if jsonb_typeof(p_product)<>'object' or v_category is null
    or v_category not in ('Feed','Probiotics','Minerals','Chemicals','Supplements','Other')
    or length(btrim(coalesce(p_unit,''))) not between 1 and 24 then
    raise exception 'Choose a valid product category and unit' using errcode='22023'; end if;
  v_weight:=nullif(p_product->>'package_weight','')::numeric;
  if v_weight is not null and (v_weight<=0 or v_weight>999999999 or v_weight<>round(v_weight,3)) then
    raise exception 'Enter a valid package weight with up to 3 decimals' using errcode='22023'; end if;
  if v_category='Feed' then
    v_brand:=case lower(btrim(p_product->>'brand')) when 'avanthi' then 'Avanti' when 'avanti' then 'Avanti'
      when 'cp' then 'CP' when 'sandhya' then 'Sandhya' when 'devi' then 'Devi' else btrim(p_product->>'brand') end;
    v_code:=btrim(p_product->>'feed_code');
    if length(coalesce(v_brand,'')) not between 1 and 100 or length(coalesce(v_code,'')) not between 1 and 32
      or v_code ~ '[[:cntrl:]]'
      or (v_brand='Avanti' and v_code<>all(array['1','2','3','3SP','3P','3S','3M','3L']))
      or (v_brand='CP' and v_code<>all(array['7701','7702','7703','7703-S','7703-P','7704-S','7704']))
      or (v_brand='Sandhya' and v_code<>all(array['Starter 1','Starter 2','Starter 3','Grower 1','Grower 2','Grower 3','Finisher']))
      or (v_brand='Devi' and v_code<>all(array['1C','2C','2P','3SP','3MP','3P','4S','4']))
      or v_weight is null or v_weight not in (10,15,20,25) or p_unit not in ('bags','kg') then
      raise exception 'Check brand, feed number and bag weight' using errcode='22023'; end if;
    v_name:=v_brand||' · Feed '||v_code; v_unit:='kg';v_package:='bags';
    v_legacy:=case when v_code ~ '^[1-5]$' then v_code::integer end;
    insert into public.feed_products(brand,product_name) values(v_brand,'Feed '||v_code) on conflict(brand,product_name) do nothing;
    select id into v_feed from public.feed_products where brand=v_brand and product_name='Feed '||v_code;
  else
    v_name:=btrim(p_product->>'name');
    if v_category in ('Probiotics','Minerals') and v_weight is null then
      raise exception 'Enter the weight of each package in kg' using errcode='22023'; end if;
    if v_weight is not null and p_unit not in ('kg','packets','bags','bottles','units') then
      raise exception 'Choose kg or packaged units' using errcode='22023'; end if;
    v_unit:=case when v_weight is not null then 'kg' else btrim(p_unit) end;
    v_package:=case when v_weight is not null then coalesce(nullif(btrim(p_product->>'package_unit'),''),'units') end;
    if v_package is not null and v_package not in ('packets','bags','bottles','units') then
      raise exception 'Choose a package unit' using errcode='22023'; end if;
  end if;
  if length(coalesce(v_name,'')) not between 1 and 120 then raise exception 'Enter a valid product name' using errcode='22023'; end if;
  select id into v_id from public.inventory_products where farm_id=p_farm and category=v_category and lower(name)=lower(v_name)
    and unit=v_unit and coalesce(package_weight,0)=coalesce(v_weight,0) and coalesce(package_unit,'')=coalesce(v_package,'');
  if v_id is null then
    insert into public.inventory_products(farm_id,category,name,brand,feed_number,feed_code,feed_product_id,unit,package_weight,package_unit)
      values(p_farm,v_category,v_name,v_brand,v_legacy,v_code,v_feed,v_unit,v_weight,v_package) returning id into v_id;
  end if;
  return v_id;
end $$;
revoke all on function public.resolve_store_edit_product(uuid,jsonb,text) from public,anon,authenticated;

-- Every affected saved cost is recalculated from its own FIFO allocations.
-- Session rounding uses cumulative paise exactly like the feed-save RPC.
create or replace function public.reprice_inventory_receipt(p_receipt uuid) returns void
language plpgsql security definer set search_path='' as $$
declare r public.inventory_receipts; u public.inventory_usage; e record; crop uuid;
  v_rate numeric; v_cost numeric; v_cumulative numeric; v_allocated numeric; v_row_cost numeric;
begin
  select * into strict r from public.inventory_receipts where id=p_receipt;
  v_rate:=coalesce(r.frozen_unit_cost,r.total_cost/r.quantity);
  update public.inventory_allocations set unit_cost=v_rate where receipt_id=r.id;
  update public.inventory_removal_allocations set unit_cost=v_rate where receipt_id=r.id;
  update public.inventory_removals m set cost=(select round(sum(a.quantity*a.unit_cost),2)
    from public.inventory_removal_allocations a where a.removal_id=m.id)
    where m.id in (select removal_id from public.inventory_removal_allocations where receipt_id=r.id);
  perform set_config('aqualedger.inventory_write','yes',true);
  for u in select x.* from public.inventory_usage x where x.id in
    (select usage_id from public.inventory_allocations where receipt_id=r.id) order by x.id for update
  loop
    select round(coalesce(sum(quantity*unit_cost),0),2) into v_cost from public.inventory_allocations where usage_id=u.id;
    update public.inventory_usage set cost=v_cost where id=u.id;
    if u.source='Feed' then
      v_cumulative:=0;v_allocated:=0;
      for e in select * from public.pond_feed_entries where pond_id=u.pond_id and feed_date=u.activity_date
        and inventory_product_id=u.product_id order by session_number,id for update
      loop
        v_cumulative:=v_cumulative+e.quantity_kg;
        v_row_cost:=round(v_cost*v_cumulative/nullif(u.quantity,0),2)-v_allocated;
        v_allocated:=v_allocated+v_row_cost;
        update public.pond_feed_entries set cost_snapshot=v_row_cost,unit_price_snapshot=round(v_cost/nullif(u.quantity,0),2),
          updated_at=clock_timestamp() where id=e.id;
      end loop;
      if v_cumulative<>u.quantity then raise exception 'Feed ledger quantity mismatch. Reopen the affected feed day before correcting this price' using errcode='22023'; end if;
    else
      update public.pond_application_entries set amount=v_cost,updated_at=clock_timestamp() where 'treatment:'||id=u.source_key;
      if not found then raise exception 'Treatment ledger record is missing. Contact support before correcting this price' using errcode='22023'; end if;
    end if;
  end loop;
  perform set_config('aqualedger.inventory_write','',true);
  for crop in select distinct x.crop_id from public.inventory_usage x join public.inventory_allocations a on a.usage_id=x.id
    where a.receipt_id=r.id loop
    perform public.reconcile_store_costs_after_reprice(crop);
  end loop;
end $$;
revoke all on function public.reprice_inventory_receipt(uuid) from public,anon,authenticated;

-- Replay weighted-average PL carrying values in actual insertion order. Crop
-- returns restore that crop's revised cost, including earlier crop increases.
create or replace function public.reprice_store_pl_ledger(p_farm uuid) returns void
language plpgsql security definer set search_path='' as $$
declare r public.store_pl_records; adjustment public.pond_cycle_edit_requests;
  v_quantity numeric:=0;v_cost numeric:=0;v_purchased numeric:=0;v_bonus numeric:=0;
  v_movement numeric;v_crop uuid;v_crop_qty numeric;v_crop_cost numeric;v_map jsonb:='{}'::jsonb;
begin
  perform set_config('aqualedger.store_entry_reprice','yes',true);
  for r in select * from public.store_pl_records where farm_id=p_farm order by created_at,id for update loop
    v_crop:=null;
    if r.cycle_edit_request_id is not null then
      select * into strict adjustment from public.pond_cycle_edit_requests where id=r.cycle_edit_request_id;
      v_crop:=adjustment.crop_id;
    elsif r.removing then
      select crop_id into v_crop from public.pond_seed_stockings where request_key=r.id;
    end if;
    if r.removing then
      if r.total_pl>v_quantity or v_quantity<=0 then raise exception 'This change exceeds PL already stocked or removed' using errcode='22023'; end if;
      v_movement:=-case when r.total_pl=v_quantity then v_cost else round(v_cost*r.total_pl/v_quantity,2) end;
      if v_crop is not null then
        v_crop_qty:=coalesce((v_map->v_crop::text->>'quantity')::numeric,0)+r.total_pl;
        v_crop_cost:=coalesce((v_map->v_crop::text->>'cost')::numeric,0)-v_movement;
        v_map:=jsonb_set(v_map,array[v_crop::text],jsonb_build_object('quantity',v_crop_qty,'cost',v_crop_cost));
      end if;
    elsif r.cycle_edit_request_id is not null then
      v_crop_qty:=(v_map->v_crop::text->>'quantity')::numeric;
      v_crop_cost:=(v_map->v_crop::text->>'cost')::numeric;
      if v_crop_qty is null or r.total_pl>v_crop_qty or v_crop_qty<=0 then
        raise exception 'PL crop return exceeds its original stocking allocation' using errcode='22023'; end if;
      v_movement:=case when r.total_pl=v_crop_qty then v_crop_cost else round(v_crop_cost*r.total_pl/v_crop_qty,2) end;
      v_map:=jsonb_set(v_map,array[v_crop::text],jsonb_build_object('quantity',v_crop_qty-r.total_pl,'cost',v_crop_cost-v_movement));
      update public.store_pl_records set total_pl_price=v_movement where id=r.id;
    else v_movement:=r.total_pl_price+r.transportation_charges;
    end if;
    v_quantity:=v_quantity+case when r.removing then -r.total_pl else r.total_pl end;
    v_purchased:=v_purchased+case when r.removing then -r.purchased_pl else r.purchased_pl end;
    v_bonus:=v_bonus+case when r.removing then -r.bonus_pl else r.bonus_pl end;
    v_cost:=v_cost+v_movement;
    if v_purchased<0 or v_bonus<0 or v_cost<0 or (v_quantity=0 and v_cost<>0) then
      raise exception 'This change exceeds PL already stocked or removed' using errcode='22023'; end if;
    update public.store_pl_cost_movements set quantity_delta=case when r.removing then -r.total_pl else r.total_pl end,
      cost_delta=v_movement where store_pl_record_id=r.id;
    if r.cycle_edit_request_id is not null then
      update public.pond_cycle_edit_requests set cost_delta=-v_movement where id=r.cycle_edit_request_id;
    end if;
    update public.manual_expenses set amount=-v_movement where store_pl_record_id=r.id and amount is distinct from -v_movement;
  end loop;
  perform set_config('aqualedger.store_entry_reprice','',true);
  for v_crop in select distinct e.crop_id from public.manual_expenses e join public.store_pl_records s on s.id=e.store_pl_record_id
    where s.farm_id=p_farm and e.crop_id is not null loop
    perform public.reconcile_store_costs_after_reprice(v_crop);
  end loop;
end $$;
revoke all on function public.reprice_store_pl_ledger(uuid) from public,anon,authenticated;

-- Shift saved before/after quantities in insertion order, never reporting-date
-- order: changing a backdated display date does not change FIFO allocation.
create or replace function public.shift_store_stock_snapshots(
  p_product uuid,p_at timestamptz,p_sequence bigint,p_delta numeric,p_including boolean
) returns void language plpgsql security definer set search_path='' as $$
declare v_product public.inventory_products; v_latest timestamptz;
begin
  if p_delta=0 then return; end if;
  select * into strict v_product from public.inventory_products where id=p_product;
  if exists(select 1 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
    where p.farm_id=v_product.farm_id and p.category=v_product.category
      and lower(p.name)=lower(v_product.name) and p.unit=v_product.unit
      and (r.received_at>p_at or (p_including and r.received_at=p_at and r.fifo_sequence>p_sequence))
      and (r.previous_quantity+p_delta<0 or r.quantity_after+p_delta<0)) then
    raise exception 'This change would make a later stock balance negative. Correct the later entries first' using errcode='22023';
  end if;
  update public.inventory_receipts r
    set previous_quantity=r.previous_quantity+p_delta,quantity_after=r.quantity_after+p_delta
    from public.inventory_products p
    where p.id=r.product_id and p.farm_id=v_product.farm_id and p.category=v_product.category
      and lower(p.name)=lower(v_product.name) and p.unit=v_product.unit
      and (r.received_at>p_at or (p_including and r.received_at=p_at and r.fifo_sequence>p_sequence));
  select max(r.received_at) into v_latest from public.inventory_receipts r
    join public.inventory_products p on p.id=r.product_id
    where p.farm_id=v_product.farm_id and p.category=v_product.category
      and lower(p.name)=lower(v_product.name) and p.unit=v_product.unit;
  if p_including or v_latest>p_at then
    if exists(select 1 from public.inventory_stock_totals where product_id=p_product and quantity+p_delta<0) then
      raise exception 'This change would make a saved restock total negative. Correct the later usage entries first' using errcode='22023';
    end if;
    update public.inventory_stock_totals set quantity=quantity+p_delta where product_id=p_product;
  end if;
end $$;
revoke all on function public.shift_store_stock_snapshots(uuid,timestamptz,bigint,numeric,boolean) from public,anon,authenticated;

drop function if exists public.edit_inventory_purchase(uuid,uuid,uuid,numeric,text,numeric,date,bigint);
create or replace function public.edit_inventory_purchase(
  p_request uuid,p_farm uuid,p_receipt uuid,p_quantity numeric,p_unit text,
  p_total_cost numeric,p_record_date date,p_expected_revision bigint,p_product jsonb default null
) returns uuid language plpgsql security definer set search_path='' as $$
declare r public.inventory_receipts; item public.inventory_products; previous_item public.inventory_products; saved public.store_entry_edit_requests;
  v_payload jsonb; v_qty numeric; v_cost numeric; v_consumed numeric; v_rate numeric;
  v_owner boolean; v_today date; v_product uuid; v_same_group boolean; v_previous numeric;
begin
  v_owner:=public.owns_inventory_farm(p_farm);
  if not public.can_add_store_stock(p_farm) then raise exception 'Store write access not granted' using errcode='42501'; end if;
  perform 1 from public.farms where id=p_farm for update;
  perform id from public.ponds where farm_id=p_farm order by id for update;
  select p.* into item from public.inventory_products p join public.inventory_receipts s on s.product_id=p.id
    where s.id=p_receipt and p.farm_id=p_farm;
  if not found then raise exception 'Store purchase not found in this farm' using errcode='22023'; end if;
  perform p.id from public.inventory_products p where p.farm_id=p_farm order by p.id for update;
  select * into r from public.inventory_receipts where id=p_receipt for update;
  if not v_owner and (r.entered_by<>auth.uid() or p_total_cost is not null or p_product is not null) then
    raise exception 'You can edit your own additions. Only the farm owner can edit purchase prices' using errcode='42501';
  end if;
  v_payload:=jsonb_build_array('purchase',p_receipt,p_quantity,p_unit,p_total_cost,p_record_date,p_expected_revision,p_product);
  select * into saved from public.store_entry_edit_requests where id=p_request;
  if found then
    if saved.farm_id<>p_farm or saved.entered_by<>auth.uid() or saved.payload<>v_payload then
      raise exception 'This edit request was already saved with different details' using errcode='22023'; end if;
    return p_receipt;
  end if;
  if p_request is null or p_expected_revision is null or p_expected_revision<>r.revision then
    raise exception 'This entry changed. Reopen it and try again' using errcode='40001'; end if;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p_farm;
  if p_record_date is null or p_record_date<date '2000-01-01' or p_record_date>v_today then
    raise exception 'Choose a Store date up to today' using errcode='22023'; end if;
  if p_quantity is null or p_quantity<=0 or p_quantity>999999999 or p_quantity<>round(p_quantity,3) then
    raise exception 'Enter a positive quantity with up to 3 decimal places' using errcode='22023'; end if;
  previous_item:=item;
  if p_product is not null then
    if r.quantity<>r.remaining or exists(select 1 from public.inventory_allocations where receipt_id=r.id)
      or exists(select 1 from public.inventory_removal_allocations where receipt_id=r.id) then
      raise exception 'Product details can change only while this purchase is completely unused' using errcode='22023'; end if;
    v_product:=public.resolve_store_edit_product(p_farm,p_product,p_unit);
    select * into strict item from public.inventory_products where id=v_product;
  end if;
  if p_unit=item.unit then v_qty:=p_quantity;
  elsif item.package_weight is not null and p_unit=item.package_unit then v_qty:=round(p_quantity*item.package_weight,3);
  else raise exception 'Choose a unit listed for this item' using errcode='22023'; end if;
  if v_qty<=0 or v_qty>99999999999.999 then raise exception 'Check the quantity and unit' using errcode='22023'; end if;
  v_consumed:=r.quantity-r.remaining;
  if v_qty<v_consumed then
    raise exception 'At least % % is required because this purchase already supplied pond use or stock removals',trim_scale(v_consumed),item.unit using errcode='22023'; end if;
  v_rate:=coalesce(r.frozen_unit_cost,r.total_cost/r.quantity);
  v_cost:=coalesce(p_total_cost,round(v_rate*v_qty,2));
  if v_cost<0 or v_cost>999999999999.99 or v_cost<>round(v_cost,2) then
    raise exception 'Enter a valid total purchase price with up to 2 decimals' using errcode='22023'; end if;
  insert into public.store_entry_edit_requests(id,farm_id,entry_id,entered_by,payload,previous_value)
    values(p_request,p_farm,r.id,auth.uid(),v_payload,to_jsonb(r));
  v_same_group:=previous_item.category=item.category and lower(previous_item.name)=lower(item.name) and previous_item.unit=item.unit;
  v_previous:=r.previous_quantity;
  if previous_item.id<>item.id then
    if not v_same_group then
      v_previous:=case when not exists(select 1 from public.inventory_receipts x join public.inventory_products p on p.id=x.product_id
        where p.farm_id=p_farm and p.category=item.category and lower(p.name)=lower(item.name) and p.unit=item.unit and x.id<>r.id)
        then 0 else null end;
    end if;
    perform public.shift_store_stock_snapshots(previous_item.id,r.received_at,r.fifo_sequence,-r.quantity,true);
    insert into public.inventory_stock_totals(product_id,quantity) values(item.id,0) on conflict(product_id) do nothing;
  end if;
  update public.inventory_receipts set product_id=item.id,quantity=v_qty,remaining=v_qty-v_consumed,total_cost=v_cost,
    edited_quantity=p_quantity,edited_unit=p_unit,record_date=p_record_date,revision=revision+1,
    frozen_unit_cost=case when p_total_cost is null then v_rate else null end,
    previous_quantity=v_previous,quantity_after=v_previous+v_qty where id=r.id;
  perform public.shift_store_stock_snapshots(item.id,r.received_at,r.fifo_sequence,
    case when previous_item.id<>item.id then v_qty else v_qty-r.quantity end,true);
  if p_total_cost is not null then perform public.reprice_inventory_receipt(r.id); end if;
  return r.id;
end $$;
revoke all on function public.edit_inventory_purchase(uuid,uuid,uuid,numeric,text,numeric,date,bigint,jsonb) from public,anon,authenticated;
grant execute on function public.edit_inventory_purchase(uuid,uuid,uuid,numeric,text,numeric,date,bigint,jsonb) to authenticated;

create or replace function public.edit_inventory_removal(
  p_request uuid,p_farm uuid,p_removal uuid,p_quantity numeric,p_unit text,
  p_record_date date,p_expected_revision bigint
) returns uuid language plpgsql security definer set search_path='' as $$
declare r public.inventory_removals; item public.inventory_products; saved public.store_entry_edit_requests;
  v_payload jsonb; v_qty numeric; v_delta numeric; v_take numeric; v_today date; a record; lot record;
begin
  if not public.owns_inventory_farm(p_farm) then raise exception 'Only the farm owner can edit stock removals' using errcode='42501'; end if;
  perform 1 from public.farms where id=p_farm for update;
  select p.* into item from public.inventory_products p join public.inventory_removals s on s.product_id=p.id
    where s.id=p_removal and p.farm_id=p_farm;
  if not found then raise exception 'Store removal not found in this farm' using errcode='22023'; end if;
  perform p.id from public.inventory_products p where p.farm_id=p_farm and p.category=item.category
    and lower(p.name)=lower(item.name) and p.unit=item.unit order by p.id for update;
  select * into r from public.inventory_removals where id=p_removal for update;
  v_payload:=jsonb_build_array('removal',p_removal,p_quantity,p_unit,p_record_date,p_expected_revision);
  select * into saved from public.store_entry_edit_requests where id=p_request;
  if found then
    if saved.farm_id<>p_farm or saved.entered_by<>auth.uid() or saved.payload<>v_payload then
      raise exception 'This edit request was already saved with different details' using errcode='22023'; end if;
    return p_removal;
  end if;
  if p_request is null or p_expected_revision is null or p_expected_revision<>r.revision then
    raise exception 'This entry changed. Reopen it and try again' using errcode='40001'; end if;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p_farm;
  if p_record_date is null or p_record_date<date '2000-01-01' or p_record_date>v_today then
    raise exception 'Choose a Store date up to today' using errcode='22023'; end if;
  if p_quantity is null or p_quantity<=0 or p_quantity>999999999 or p_quantity<>round(p_quantity,3) then
    raise exception 'Enter a positive quantity with up to 3 decimal places' using errcode='22023'; end if;
  if p_unit=item.unit then v_qty:=p_quantity;
  elsif item.package_weight is not null and p_unit=item.package_unit then v_qty:=round(p_quantity*item.package_weight,3);
  else raise exception 'Choose a unit listed for this item' using errcode='22023'; end if;
  if v_qty<=0 or v_qty>99999999999.999 then raise exception 'Check the quantity and unit' using errcode='22023'; end if;
  insert into public.store_entry_edit_requests(id,farm_id,entry_id,entered_by,payload,previous_value)
    values(p_request,p_farm,r.id,auth.uid(),v_payload,to_jsonb(r));
  v_delta:=v_qty-r.quantity;
  if v_delta>0 then
    if v_delta>(select coalesce(sum(remaining),0) from public.inventory_receipts where product_id=item.id) then
      raise exception 'Not enough stock. Reduce this removal or add stock first' using errcode='22023'; end if;
    for lot in select * from public.inventory_receipts where product_id=item.id and remaining>0
      order by received_at,fifo_sequence,id for update loop
      v_take:=least(v_delta,lot.remaining);
      insert into public.inventory_removal_allocations(removal_id,receipt_id,quantity,unit_cost)
        values(r.id,lot.id,v_take,coalesce(lot.frozen_unit_cost,lot.total_cost/lot.quantity));
      update public.inventory_receipts set remaining=remaining-v_take where id=lot.id;
      v_delta:=v_delta-v_take; exit when v_delta=0;
    end loop;
  elsif v_delta<0 then
    v_delta:=-v_delta;
    for a in select * from public.inventory_removal_allocations where removal_id=r.id order by id desc for update loop
      v_take:=least(v_delta,a.quantity);
      update public.inventory_receipts set remaining=remaining+v_take where id=a.receipt_id;
      if v_take=a.quantity then delete from public.inventory_removal_allocations where id=a.id;
      else update public.inventory_removal_allocations set quantity=quantity-v_take where id=a.id; end if;
      v_delta:=v_delta-v_take; exit when v_delta=0;
    end loop;
    if v_delta<>0 then raise exception 'Removal allocation mismatch. Contact support' using errcode='22023'; end if;
  end if;
  update public.inventory_removals set quantity=v_qty,record_date=p_record_date,revision=revision+1,
    edited_quantity=p_quantity,edited_unit=p_unit,
    cost=(select round(coalesce(sum(quantity*unit_cost),0),2) from public.inventory_removal_allocations where removal_id=r.id)
    where id=r.id;
  perform public.shift_store_stock_snapshots(item.id,r.stock_snapshot_at,0,r.quantity-v_qty,false);
  return r.id;
end $$;
revoke all on function public.edit_inventory_removal(uuid,uuid,uuid,numeric,text,date,bigint) from public,anon,authenticated;
grant execute on function public.edit_inventory_removal(uuid,uuid,uuid,numeric,text,date,bigint) to authenticated;

-- Only the private correction RPC can update PL ledgers; clients still have
-- no UPDATE/DELETE privilege. Crop-linked stocking records stay immutable.
create or replace function public.prevent_store_pl_record_change() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_op='UPDATE' and tg_table_name in ('store_pl_records','store_pl_cost_movements','pond_cycle_edit_requests')
    and coalesce(current_setting('aqualedger.store_entry_reprice',true),'')='yes' then return new; end if;
  if tg_op='UPDATE' and tg_table_name in ('store_pl_records','store_pl_cost_movements')
    and coalesce(current_setting('aqualedger.store_entry_edit',true),'')='yes' then return new; end if;
  raise exception 'Edit PL through Manage Item. Saved pond allocations cannot be changed or deleted' using errcode='42501';
end $$;
revoke all on function public.prevent_store_pl_record_change() from public,anon,authenticated;

create or replace function public.protect_store_pl_expense() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_valid boolean;
begin
  if tg_op='UPDATE' and old.store_pl_record_id is not null
    and coalesce(current_setting('aqualedger.store_entry_reprice',true),'')='yes'
    and (to_jsonb(new)-array['amount','updated_at'])=(to_jsonb(old)-array['amount','updated_at'])
    and new.amount=(select -cost_delta from public.store_pl_cost_movements where store_pl_record_id=old.store_pl_record_id) then
    return new;
  end if;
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

create or replace function public.edit_store_pl_record(
  p_request uuid,p_farm uuid,p_record uuid,p_date date,p_purchased bigint,p_bonus bigint,
  p_each_price numeric,p_total_price numeric,p_transport numeric,p_expected_revision bigint
) returns uuid language plpgsql security definer set search_path='' as $$
declare r public.store_pl_records; saved public.store_entry_edit_requests; m public.store_pl_cost_movements;
  v_payload jsonb; v_owner boolean; v_locked boolean; v_today date; v_total bigint;
  v_each numeric; v_bill numeric; v_transport numeric; v_new_cost numeric; v_landed_rate numeric;
  v_available numeric; v_cost numeric; v_change bigint; v_take numeric;
begin
  v_owner:=public.owns_inventory_farm(p_farm);
  if not public.can_add_store_stock(p_farm) then raise exception 'Store write access not granted' using errcode='42501'; end if;
  perform 1 from public.farms where id=p_farm for update;
  perform id from public.ponds where farm_id=p_farm order by id for update;
  select * into r from public.store_pl_records where id=p_record and farm_id=p_farm for update;
  if not found then raise exception 'PL entry not found in this farm' using errcode='22023'; end if;
  if (r.removing and not v_owner) or (not v_owner and (r.entered_by<>auth.uid()
    or p_each_price is not null or p_total_price is not null or p_transport is not null)) then
    raise exception 'Only the farm owner can edit removals and prices. You can edit your own additions' using errcode='42501'; end if;
  if r.cycle_edit_request_id is not null or exists(select 1 from public.pond_seed_stockings where request_key=r.id)
    or exists(select 1 from public.manual_expenses where store_pl_record_id=r.id) then
    raise exception 'This PL removal belongs to a pond cycle. Edit the pond cycle instead' using errcode='22023'; end if;
  v_payload:=jsonb_build_array('pl',p_record,p_date,p_purchased,p_bonus,p_each_price,p_total_price,p_transport,p_expected_revision);
  select * into saved from public.store_entry_edit_requests where id=p_request;
  if found then
    if saved.farm_id<>p_farm or saved.entered_by<>auth.uid() or saved.payload<>v_payload then
      raise exception 'This edit request was already saved with different details' using errcode='22023'; end if;
    return p_record;
  end if;
  if p_request is null or p_expected_revision is null or p_expected_revision<>r.revision then
    raise exception 'This entry changed. Reopen it and try again' using errcode='40001'; end if;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p_farm;
  if p_date is null or p_date<date '2000-01-01' or p_date>v_today then
    raise exception 'Choose a Store date up to today' using errcode='22023'; end if;
  if p_purchased is null or p_bonus is null or p_purchased not between 0 and 999999999
    or p_bonus not between 0 and 999999999 or p_purchased+p_bonus<=0 or (not r.removing and p_purchased=0) then
    raise exception 'Enter valid whole PL quantities. An addition must include Purchased PL' using errcode='22023'; end if;
  v_total:=p_purchased+p_bonus;
  select * into strict m from public.store_pl_cost_movements where store_pl_record_id=r.id;
  v_locked:=not r.removing and exists(select 1 from public.store_pl_records s where s.farm_id=p_farm
    and s.removing and (s.created_at,s.id)>(r.created_at,r.id));
  v_each:=coalesce(p_each_price,r.each_pl_price_rupees);
  v_landed_rate:=coalesce(r.frozen_landed_unit_cost,(r.total_pl_price+r.transportation_charges)/r.total_pl);
  -- NULL prices explicitly mean preserve carrying rate. Bonus quantities are
  -- included in landed cost; preserving the purchased-only rate is insufficient.
  v_transport:=coalesce(p_transport,round(r.transportation_charges*v_total/r.total_pl,2));
  v_bill:=coalesce(p_total_price,round(v_landed_rate*v_total,2)-v_transport);
  if v_each not between 0 and 9999999999.999999 or v_each<>round(v_each,6)
    or v_bill not between 0 and 9999999999.99 or v_bill<>round(v_bill,2)
    or v_transport not between 0 and 9999999999.99 or v_transport<>round(v_transport,2) then
    raise exception 'Check the PL price and transportation charges' using errcode='22023'; end if;
  if r.removing then
    select coalesce(sum(quantity_delta),0),coalesce(sum(cost_delta),0) into v_available,v_cost
      from public.store_pl_cost_movements where farm_id=p_farm;
    v_change:=v_total-r.total_pl;
    if v_change>0 then
      if v_change>v_available then raise exception 'Not enough PL stock for this removal' using errcode='22023'; end if;
      v_take:=case when v_change=v_available then v_cost else round(v_cost*v_change/v_available,2) end;
      v_new_cost:=m.cost_delta-v_take;
    else
      v_new_cost:=case when v_total=r.total_pl then m.cost_delta else round(m.cost_delta*v_total/r.total_pl,2) end;
    end if;
  else v_new_cost:=v_bill+v_transport;
  end if;
  insert into public.store_entry_edit_requests(id,farm_id,entry_id,entered_by,payload,previous_value)
    values(p_request,p_farm,r.id,auth.uid(),v_payload,to_jsonb(r));
  perform set_config('aqualedger.store_entry_edit','yes',true);
  update public.store_pl_records set record_date=p_date,purchased_pl=p_purchased,bonus_pl=p_bonus,
    each_pl_price_rupees=v_each,total_pl_price=v_bill,transportation_charges=v_transport,revision=revision+1,
    frozen_landed_unit_cost=case when not r.removing and p_total_price is null and p_transport is null
      then v_landed_rate else null end where id=r.id;
  update public.store_pl_cost_movements set quantity_delta=case when r.removing then -v_total else v_total end,
    cost_delta=v_new_cost where store_pl_record_id=r.id;
  perform set_config('aqualedger.store_entry_edit','',true);
  perform public.reprice_store_pl_ledger(p_farm);
  -- Reject a negative component or valuation at any saved point, not just the
  -- final balance. A later purchase cannot fund an earlier edited removal.
  if exists(select 1 from (
    select sum(case when s.removing then -s.purchased_pl else s.purchased_pl end) over w purchased,
      sum(case when s.removing then -s.bonus_pl else s.bonus_pl end) over w bonus,
      sum(c.cost_delta) over w value
    from public.store_pl_records s join public.store_pl_cost_movements c on c.store_pl_record_id=s.id
    where s.farm_id=p_farm window w as(order by s.created_at,s.id rows unbounded preceding)
  ) balance where purchased<0 or bonus<0 or value<0 or (purchased+bonus=0 and value<>0)) then
    raise exception 'This change would exceed PL already stocked or removed, or leave an invalid stock value. Correct the dependent entries first' using errcode='22023'; end if;
  return r.id;
end $$;
revoke all on function public.edit_store_pl_record(uuid,uuid,uuid,date,bigint,bigint,numeric,numeric,numeric,bigint) from public,anon,authenticated;
grant execute on function public.edit_store_pl_record(uuid,uuid,uuid,date,bigint,bigint,numeric,numeric,numeric,bigint) to authenticated;

create or replace function public.get_store_edit_history(p_farm uuid,p_offset integer default 0,p_limit integer default 100)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_owner boolean; v_add boolean;
begin
  if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
  if p_offset is null or p_offset<0 or p_limit is null or p_limit not between 1 and 200 then
    raise exception 'Invalid history page' using errcode='22023'; end if;
  v_owner:=public.owns_inventory_farm(p_farm); v_add:=public.can_add_store_stock(p_farm);
  return coalesce((select jsonb_agg(h.row order by h.created_at desc,h.id desc) from (
    select q.* from (
      select r.id,r.received_at created_at,jsonb_build_object('id',r.id,'kind','purchase','product_id',p.id,
        'category',p.category,'name',p.name,'unit',p.unit,'brand',p.brand,'feed_code',p.feed_code,'feed_number',p.feed_number,
        'package_weight',p.package_weight,'package_unit',p.package_unit,'quantity',r.quantity,'remaining',r.remaining,
        'purchase_quantity',coalesce(r.edited_quantity,case when jsonb_typeof(r.request_payload->5)='number' then (r.request_payload->>5)::numeric end,r.quantity),
        'purchase_unit',coalesce(r.edited_unit,r.request_payload->>6,p.unit),
        'total_cost',case when v_owner then r.total_cost end,
        'unit_cost',case when v_owner then coalesce(r.frozen_unit_cost,r.total_cost/r.quantity) end,
        'record_date',coalesce(r.record_date,(r.received_at at time zone f.timezone)::date),'created_at',r.received_at,
        'revision',r.revision,'consumed_quantity',r.quantity-r.remaining,'unit_price_locked',false,
        'can_edit',v_owner or (v_add and r.entered_by=auth.uid()),'can_edit_price',v_owner,
        'can_edit_product',v_owner and r.quantity=r.remaining
          and not exists(select 1 from public.inventory_allocations a where a.receipt_id=r.id)
          and not exists(select 1 from public.inventory_removal_allocations a where a.receipt_id=r.id),
        'previous_quantity',r.previous_quantity,
        'quantity_after',r.quantity_after,'actor_name',coalesce(r.actor_name_snapshot,a.full_name,'Name not recorded')) row
      from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
      join public.farms f on f.id=p.farm_id left join public.profiles a on a.id=r.entered_by where p.farm_id=p_farm
      union all
      select r.id,r.created_at,jsonb_build_object('id',r.id,'kind','removal','product_id',p.id,
        'category',p.category,'name',p.name,'unit',p.unit,'package_weight',p.package_weight,'package_unit',p.package_unit,
        'quantity',r.quantity,'purchase_quantity',coalesce(r.edited_quantity,case when jsonb_typeof(r.request_payload->2)='number' then (r.request_payload->>2)::numeric end,r.quantity),
        'purchase_unit',coalesce(r.edited_unit,r.request_payload->>3,p.unit),'total_cost',case when v_owner then r.cost end,
        'record_date',coalesce(r.record_date,(r.created_at at time zone f.timezone)::date),'created_at',r.created_at,
        'revision',r.revision,'unit_price_locked',false,'can_edit_price',false,'can_edit',v_owner,'actor_name',coalesce(a.full_name,'Name not recorded'))
      from public.inventory_removals r join public.inventory_products p on p.id=r.product_id
      join public.farms f on f.id=p.farm_id left join public.profiles a on a.id=r.entered_by where p.farm_id=p_farm
      union all
      select r.id,r.created_at,jsonb_build_object('id',r.id,'kind',case when r.removing then 'pl_removal' else 'pl_purchase' end,
        'category','PL Purchase','name','PL','unit','PL','quantity',r.total_pl,'purchase_quantity',r.total_pl,'purchase_unit','PL',
        'purchased_pl',r.purchased_pl,'bonus_pl',r.bonus_pl,'each_price',case when v_owner then r.each_pl_price_rupees end,
        'total_price',case when v_owner then r.total_pl_price end,'transportation_charges',case when v_owner then r.transportation_charges end,
        'total_cost',case when v_owner then r.total_pl_price+r.transportation_charges end,
        'landed_unit_cost',case when v_owner then coalesce(r.frozen_landed_unit_cost,(r.total_pl_price+r.transportation_charges)/r.total_pl) end,
        'record_date',r.record_date,'created_at',r.created_at,'revision',r.revision,
        'unit_price_locked',false,'can_edit_price',v_owner,
        'can_edit',(v_owner or (v_add and not r.removing and r.entered_by=auth.uid()))
          and r.cycle_edit_request_id is null
          and not exists(select 1 from public.pond_seed_stockings s where s.request_key=r.id)
          and not exists(select 1 from public.manual_expenses e where e.store_pl_record_id=r.id),
        'crop_linked',r.cycle_edit_request_id is not null
          or exists(select 1 from public.pond_seed_stockings s where s.request_key=r.id)
          or exists(select 1 from public.manual_expenses e where e.store_pl_record_id=r.id),
        'actor_name',coalesce(a.full_name,'Name not recorded'))
      from public.store_pl_records r left join public.profiles a on a.id=r.entered_by where r.farm_id=p_farm
    ) q order by q.created_at desc,q.id desc limit p_limit offset p_offset
  ) h),'[]'::jsonb);
end $$;
revoke all on function public.get_store_edit_history(uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.get_store_edit_history(uuid,integer,integer) to authenticated;

-- Future allocations retain the saved rate even when a corrected bill
-- rounds to a different fractional paise per kilogram.
create or replace function public.resize_inventory_usage(p_usage uuid,p_quantity numeric) returns numeric
language plpgsql security definer set search_path='' as $$
declare u public.inventory_usage; a record; r record; delta numeric; take numeric; v_cost numeric;
begin
 select * into u from public.inventory_usage where id=p_usage for update;
 perform 1 from public.inventory_products where id=u.product_id for update;
 delta:=p_quantity-u.quantity;
 if delta>0 then
   if delta>(select coalesce(sum(remaining),0) from public.inventory_receipts where product_id=u.product_id) then
     raise exception 'Not enough stock. Reduce the quantity or add stock first.' using errcode='22023';
   end if;
   for r in select * from public.inventory_receipts where product_id=u.product_id and remaining>0 order by received_at,fifo_sequence,id for update loop
     take:=least(delta,r.remaining);
     insert into public.inventory_allocations(usage_id,receipt_id,quantity,unit_cost) values(u.id,r.id,take,coalesce(r.frozen_unit_cost,r.total_cost/r.quantity));
     update public.inventory_receipts set remaining=remaining-take where id=r.id;
     delta:=delta-take; exit when delta=0;
   end loop;
 elsif delta<0 then
   delta:=-delta;
   for a in select * from public.inventory_allocations where usage_id=u.id order by id desc for update loop
     take:=least(delta,a.quantity);
     update public.inventory_receipts set remaining=remaining+take where id=a.receipt_id;
     if take=a.quantity then delete from public.inventory_allocations where id=a.id;
     else update public.inventory_allocations set quantity=quantity-take where id=a.id; end if;
     delta:=delta-take; exit when delta=0;
   end loop;
 end if;
 select round(coalesce(sum(quantity*unit_cost),0),2) into v_cost from public.inventory_allocations where usage_id=u.id;
 update public.inventory_usage set quantity=p_quantity,cost=v_cost,entered_by=auth.uid() where id=u.id;
 return v_cost;
end $$;

create or replace function public.remove_inventory_stock(p_request uuid,p_farm uuid,p_product uuid,p_quantity numeric,p_unit text)
returns void language plpgsql security definer set search_path='' as $$
declare item public.inventory_products; old public.inventory_removals; payload jsonb;
  qty numeric; available numeric; delta numeric; take numeric; v_cost numeric:=0; lot record;
begin
  if not public.owns_inventory_farm(p_farm) then
    raise exception 'Only the farm owner can remove stock.' using errcode='42501';
  end if;
  perform 1 from public.farms where id=p_farm for update;
  payload:=jsonb_build_array(p_farm,p_product,p_quantity,p_unit);
  select * into old from public.inventory_removals where id=p_request;
  if found then
    if old.entered_by<>auth.uid() or old.request_payload<>payload then
      raise exception 'This removal was already saved with different details. Reopen Manage Item to make another removal.' using errcode='22023';
    end if;
    return;
  end if;
  if p_request is null or p_quantity is null or p_quantity<=0 or p_quantity>999999999 or p_quantity<>round(p_quantity,3) then
    raise exception 'Enter a quantity greater than zero, with up to 3 decimal places.' using errcode='22023';
  end if;
  -- All stock writers lock the product before consuming receipt lots.
  select * into item from public.inventory_products where id=p_product and farm_id=p_farm for update;
  if not found then
    raise exception 'This item is not in your farm inventory. Select an available item.' using errcode='22023';
  end if;
  if p_unit=item.unit then qty:=p_quantity;
  elsif item.package_weight is not null and p_unit=item.package_unit then qty:=round(p_quantity*item.package_weight,3);
  else raise exception 'Choose a unit listed for this item.' using errcode='22023'; end if;
  if qty<=0 or qty>99999999999.999 then
    raise exception 'The quantity is too small or too large. Check the quantity and unit.' using errcode='22023';
  end if;
  select coalesce(sum(remaining),0) into available from public.inventory_receipts where product_id=item.id;
  if available<=0 then
    raise exception '% has no stock available. Select another item.',item.name using errcode='22023';
  end if;
  if qty>available then
    raise exception 'Only % % of % is available. Enter a smaller quantity.',trim_scale(available),item.unit,item.name using errcode='22023';
  end if;
  insert into public.inventory_removals(id,product_id,quantity,cost,entered_by,request_payload)
    values(p_request,item.id,qty,0,auth.uid(),payload);
  delta:=qty;
  for lot in select * from public.inventory_receipts where product_id=item.id and remaining>0 order by received_at,fifo_sequence,id for update loop
    take:=least(delta,lot.remaining);
    insert into public.inventory_removal_allocations(removal_id,receipt_id,quantity,unit_cost)
      values(p_request,lot.id,take,coalesce(lot.frozen_unit_cost,lot.total_cost/lot.quantity));
    update public.inventory_receipts set remaining=remaining-take where id=lot.id;
    v_cost:=v_cost+take*coalesce(lot.frozen_unit_cost,lot.total_cost/lot.quantity);
    delta:=delta-take;
    exit when delta=0;
  end loop;
  update public.inventory_removals set cost=round(v_cost,2) where id=p_request;
end $$;

create or replace function public.get_inventory_stock(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  v_prices boolean;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Farm access not granted' using errcode='42501';
  end if;
  v_prices:=public.owns_inventory_farm(p_farm);
  return coalesce((
    select jsonb_agg(to_jsonb(s) order by s.category,s.name) from (
      select p.*,
        greatest(coalesce(t.quantity,0),coalesce(sum(r.remaining),0)) total,
        coalesce(sum(r.remaining),0) remaining,
        coalesce(sum(r.quantity),0) purchased_total,
        -- Each remaining receipt keeps its original purchase rate, matching
        -- FIFO usage/removals. Retain precision until the UI formats money.
        case when not v_prices then null
          when bool_or(r.remaining>0 and
            (r.quantity is null or r.quantity<=0 or r.remaining>r.quantity
              or r.total_cost is null or r.total_cost<0)) then null
          else coalesce(sum(r.remaining*coalesce(r.frozen_unit_cost,r.total_cost/nullif(r.quantity,0))),0)
        end remaining_value
      from public.inventory_products p
      left join public.inventory_receipts r on r.product_id=p.id
      left join public.inventory_stock_totals t on t.product_id=p.id
      where p.farm_id=p_farm
      group by p.id,t.quantity
    ) s
  ),'[]'::jsonb);
end $$;

create or replace function public.get_store_stock_history(
  p_farm uuid, p_offset integer default 0, p_limit integer default 100
) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  v_prices boolean;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Farm access not granted' using errcode='42501';
  end if;
  if p_offset is null or p_offset<0 or p_limit is null or p_limit not between 1 and 200 then
    raise exception 'Invalid history page' using errcode='22023';
  end if;
  v_prices := public.owns_inventory_farm(p_farm);
  return coalesce((
    select jsonb_agg(
      to_jsonb(h) - case when v_prices then array[]::text[] else array['total_cost'] end
      order by h.received_at desc,h.fifo_sequence desc,h.id desc
    ) from (
      select r.id,r.product_id,r.quantity,r.previous_quantity,r.quantity_after,
        r.received_at,r.record_date,r.fifo_sequence,r.entered_by,
        coalesce(r.record_date,(r.received_at at time zone coalesce(f.timezone,'Asia/Kolkata'))::date) purchase_date,
        coalesce(r.actor_name_snapshot,nullif(btrim(actor.full_name),''),'Name not recorded') actor_name,
        r.actor_role_snapshot actor_role,p.name,p.category,p.unit,p.brand,
        p.feed_number,p.feed_code,p.package_weight,p.package_unit,
        coalesce(r.edited_quantity,case when jsonb_typeof(r.request_payload)='array'
          and jsonb_typeof(r.request_payload->5)='number'
          then (r.request_payload->>5)::numeric end) purchase_quantity,
        coalesce(r.edited_unit,case when jsonb_typeof(r.request_payload)='array'
          and jsonb_typeof(r.request_payload->6)='string'
          then r.request_payload->>6 end) purchase_unit,
        case when v_prices then r.total_cost else null end total_cost
      from public.inventory_receipts r
      join public.inventory_products p on p.id=r.product_id
      join public.farms f on f.id=p.farm_id
      left join public.profiles actor on actor.id=r.entered_by
      where p.farm_id=p_farm
      order by r.received_at desc,r.fifo_sequence desc,r.id desc
      limit p_limit offset p_offset
    ) h
  ),'[]'::jsonb);
end $$;

notify pgrst,'reload schema';
commit;
