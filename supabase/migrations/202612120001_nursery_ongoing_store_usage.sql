-- Allow ongoing Store usage after nursery transfers without changing transferred history.
-- Transfers include source activity through shift_date, inclusive. Incoming
-- transfers do not freeze a destination's own feed or treatment records.
begin;

create or replace function public.store_activity_is_protected(p_crop uuid,p_day date)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.pond_crop_cycles c where c.id=p_crop and
  (c.closed_at is not null or exists(select 1 from public.pond_nursery_transfers t
   where t.source_crop_id=c.id and (p_day is null or p_day<=t.shift_date))))
$$;
revoke all on function public.store_activity_is_protected(uuid,date) from public,anon,authenticated;

-- Keep purchase/receipt/PL protection at cycle scope; only allocations use
-- the narrower activity date. Reset and category-only correction rules remain.
create or replace function public.guard_store_lifecycle() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_crop uuid; v_product public.inventory_products; v_receipt public.inventory_receipts; v_activity date;
begin
 if tg_op='DELETE' and public.farm_reset_deleting(to_jsonb(old)) then return old; end if;
 if tg_table_name='inventory_products' then
  if row(new.farm_id,new.category,new.name,new.brand,new.feed_number,new.feed_code,new.feed_product_id,
    new.unit,new.package_weight,new.package_unit) is distinct from
   row(old.farm_id,old.category,old.name,old.brand,old.feed_number,old.feed_code,old.feed_product_id,
    old.unit,old.package_weight,old.package_unit) then
   raise exception 'Correct the purchase to a different pack option. Saved pack definitions keep their history.' using errcode='22023';
  end if;
 elsif tg_table_name='inventory_receipts' then
  if tg_op='INSERT' or new.product_id is distinct from old.product_id then
   select * into v_product from public.inventory_products where id=new.product_id for update;
   if v_product.retired_at is not null then
    raise exception 'This pack option is retired. Restore it in Store or choose another pack option.' using errcode='22023';
   end if;
  end if;
  if tg_op='UPDATE' and row(new.product_id,new.quantity,new.total_cost,new.record_date)
    is distinct from row(old.product_id,old.quantity,old.total_cost,old.record_date)
    and public.store_receipt_is_protected(old.id)
    and not public.store_category_only_change(to_jsonb(old),to_jsonb(new)) then
   raise exception 'This purchase contributes to a closed or nursery-transferred cycle. Its purchase details are protected; you can block remaining stock.' using errcode='22023';
  end if;
 elsif tg_table_name='store_pl_records' then
  if public.store_pl_purchase_is_protected(old.id) and row(new.purchased_pl,new.bonus_pl,new.each_pl_price_rupees,
    new.total_pl_price,new.transportation_charges,new.record_date) is distinct from
   row(old.purchased_pl,old.bonus_pl,old.each_pl_price_rupees,
    old.total_pl_price,old.transportation_charges,old.record_date) then
   raise exception 'This PL purchase has supplied stocking or stock removals. Correct stocking through its pond cycle; use Reset farm data for testing.' using errcode='22023';
  end if;
 elsif tg_table_name in ('inventory_allocations','inventory_removal_allocations') then
  if tg_op<>'INSERT' and tg_table_name='inventory_allocations' then
   select crop_id,activity_date into v_crop,v_activity from public.inventory_usage where id=old.usage_id;
   if public.store_activity_is_protected(v_crop,v_activity) then
    raise exception 'This usage belongs to a closed or nursery-transferred cycle. Use Reset farm data for testing.' using errcode='22023';
   end if;
  end if;
  if tg_op='INSERT' or (tg_op='UPDATE' and (new.receipt_id<>old.receipt_id or new.quantity>old.quantity)) then
   select * into v_receipt from public.inventory_receipts where id=new.receipt_id for update;
   if v_receipt.usage_blocked_at is not null then
    raise exception 'This purchase is blocked from use. Restore its availability or choose other stock.' using errcode='22023';
   end if;
  end if;

 end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;
revoke all on function public.guard_store_lifecycle() from public,anon,authenticated;

create or replace function public.resize_inventory_usage(p_usage uuid,p_quantity numeric) returns numeric
language plpgsql security definer set search_path='' as $$
declare u public.inventory_usage; a record; r record; delta numeric; take numeric; v_cost numeric;
begin
 select * into strict u from public.inventory_usage where id=p_usage for update;
 perform 1 from public.inventory_products where id=u.product_id for update;
 delta:=p_quantity-u.quantity;
 if delta<>0 and public.store_activity_is_protected(u.crop_id,u.activity_date) then
  raise exception 'This usage is in a closed cycle or dated on/before an outgoing nursery transfer and is protected. Choose a later date for ongoing usage.' using errcode='22023';
 end if;
 if delta>0 then
  if delta>(select coalesce(sum(remaining),0) from public.inventory_receipts
    where product_id=u.product_id and usage_blocked_at is null) then
   raise exception 'Not enough available stock. Some stock may be blocked. Add stock, unblock a purchase or reduce the quantity.' using errcode='22023';
  end if;
  for r in select * from public.inventory_receipts where product_id=u.product_id and remaining>0
    and usage_blocked_at is null order by received_at,fifo_sequence,id for update loop
   take:=least(delta,r.remaining);
   insert into public.inventory_allocations(usage_id,receipt_id,quantity,unit_cost)
    values(u.id,r.id,take,coalesce(r.frozen_unit_cost,r.total_cost/r.quantity));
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
revoke all on function public.resize_inventory_usage(uuid,numeric) from public,anon,authenticated;


-- Lock the same pond row as Save/Shift before evaluating both sides of an edit.
-- Checking inserts prevents backdated additions from rewriting transferred totals.
create or replace function public.guard_store_pond_activity() returns trigger
language plpgsql security definer set search_path='' as $$
declare
 row_data jsonb; prior_data jsonb; crop uuid; prior_crop uuid;
 day date; prior_day date; tz text; pond uuid;
begin
 if tg_op='DELETE' and public.farm_reset_deleting(to_jsonb(old)) then return old; end if;
 if tg_op='UPDATE' and (to_jsonb(new)-array['updated_at','entered_by'])
     is not distinct from (to_jsonb(old)-array['updated_at','entered_by']) then return new; end if;
 row_data:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
 pond:=(row_data->>'pond_id')::uuid;
 perform 1 from public.ponds p where p.id=pond or
   (tg_op='UPDATE' and p.id=old.pond_id) order by p.id for update;
 select f.timezone into tz from public.ponds p join public.farms f on f.id=p.farm_id where p.id=pond;
 day:=coalesce((row_data->>'feed_date')::date,(row_data->>'treatment_date')::date,
   ((row_data->>'application_date')::timestamptz at time zone coalesce(tz,'Asia/Kolkata'))::date);
 select l.crop_id into crop from public.pond_cycle_record_links l
   where l.source_table=tg_table_name and l.record_id=row_data->>'id';
 if crop is null then
  select c.id into crop from public.pond_crop_cycles c where c.pond_id=pond and c.closed_at is null;
 end if;
 if tg_op='UPDATE' then
  prior_data:=to_jsonb(old);
  select f.timezone into tz from public.ponds p join public.farms f on f.id=p.farm_id where p.id=old.pond_id;
  prior_day:=coalesce((prior_data->>'feed_date')::date,(prior_data->>'treatment_date')::date,
    ((prior_data->>'application_date')::timestamptz at time zone coalesce(tz,'Asia/Kolkata'))::date);
  select l.crop_id into prior_crop from public.pond_cycle_record_links l
    where l.source_table=tg_table_name and l.record_id=old.id::text;
  if public.store_activity_is_protected(prior_crop,prior_day) then
   raise exception 'This record is in a closed cycle or dated on/before an outgoing nursery transfer and is protected.' using errcode='22023';
  end if;
 end if;
 if public.store_activity_is_protected(crop,day) then
  raise exception 'This record is in a closed cycle or dated on/before an outgoing nursery transfer and is protected. Choose a later date for ongoing usage.' using errcode='22023';
 end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;
revoke all on function public.guard_store_pond_activity() from public,anon,authenticated;
drop trigger if exists store_lifecycle_feed on public.pond_feed_entries;
create trigger store_lifecycle_feed before insert or update or delete on public.pond_feed_entries
 for each row execute function public.guard_store_pond_activity();
drop trigger if exists store_lifecycle_treatment on public.pond_application_entries;
create trigger store_lifecycle_treatment before insert or update or delete on public.pond_application_entries
 for each row execute function public.guard_store_pond_activity();

notify pgrst,'reload schema';
commit;
