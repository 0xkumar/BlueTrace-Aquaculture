-- A Store lot becomes usable on its chosen purchase day, including that day.
-- Legacy receipts without record_date use the farm-local day they were added.
-- Keep existing history and FIFO costs; apply the rule to new allocations and
-- date corrections. This migration is safe to apply again in SQL Editor.
begin;

create or replace function public.store_receipt_purchase_date(p_receipt uuid)
returns date language sql stable security definer set search_path='' as $$
 select coalesce(r.record_date,(r.received_at at time zone coalesce(f.timezone,'Asia/Kolkata'))::date)
 from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
 join public.farms f on f.id=p.farm_id where r.id=p_receipt
$$;
revoke all on function public.store_receipt_purchase_date(uuid) from public,anon,authenticated;

create or replace function public.guard_store_purchase_usage_date() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_day date; v_purchase date; v_product uuid;
begin
 if tg_table_name='inventory_allocations' then
  if tg_op='UPDATE' and new.receipt_id=old.receipt_id and new.usage_id=old.usage_id
    and new.quantity<=old.quantity then return new; end if;
  select activity_date,product_id into v_day,v_product from public.inventory_usage where id=new.usage_id;
  perform 1 from public.inventory_products where id=v_product for update;
  perform 1 from public.inventory_receipts where id=new.receipt_id for update;
  v_purchase:=public.store_receipt_purchase_date(new.receipt_id);
  if v_purchase is null or v_day<v_purchase then
   raise exception 'Store stock cannot be used before its purchase date. Choose a later usage date or correct the Store purchase date.' using errcode='22023';
  end if;
 elsif tg_table_name='inventory_usage' then
  if new.activity_date is not distinct from old.activity_date then return new; end if;
  perform 1 from public.inventory_products where id=new.product_id for update;
  if exists(select 1 from public.inventory_allocations a where a.usage_id=new.id
    and new.activity_date<public.store_receipt_purchase_date(a.receipt_id)) then
   raise exception 'Store stock cannot be used before its purchase date. Save the date correction through the pond records form to reallocate eligible stock.' using errcode='22023';
  end if;
 elsif tg_table_name='inventory_receipts' then
  if (new.record_date,new.received_at) is not distinct from (old.record_date,old.received_at) then return new; end if;
  select coalesce(new.record_date,(new.received_at at time zone coalesce(f.timezone,'Asia/Kolkata'))::date)
    into v_purchase from public.inventory_products p join public.farms f on f.id=p.farm_id where p.id=new.product_id;
  perform 1 from public.inventory_products where id=new.product_id for update;
  if exists(select 1 from public.inventory_allocations a join public.inventory_usage u on u.id=a.usage_id
    where a.receipt_id=new.id and u.activity_date<v_purchase) then
   raise exception 'The purchase date cannot be later than pond usage supplied by this purchase. Correct the usage date first.' using errcode='22023';
  end if;
 end if;
 return new;
end $$;
revoke all on function public.guard_store_purchase_usage_date() from public,anon,authenticated;
drop trigger if exists zz_store_allocation_purchase_date on public.inventory_allocations;
create trigger zz_store_allocation_purchase_date before insert or update on public.inventory_allocations
 for each row execute function public.guard_store_purchase_usage_date();
drop trigger if exists zz_store_usage_purchase_date on public.inventory_usage;
create trigger zz_store_usage_purchase_date before update of activity_date on public.inventory_usage
 for each row execute function public.guard_store_purchase_usage_date();
drop trigger if exists zz_store_receipt_purchase_date on public.inventory_receipts;
create trigger zz_store_receipt_purchase_date before update of record_date,received_at on public.inventory_receipts
 for each row execute function public.guard_store_purchase_usage_date();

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
   raise exception 'Not enough stock. Reduce the quantity or add stock first.' using errcode='22023';
  end if;
  if delta>(select coalesce(sum(remaining),0) from public.inventory_receipts
    where product_id=u.product_id and usage_blocked_at is null
      and public.store_receipt_purchase_date(id)<=u.activity_date) then
   raise exception 'Not enough Store stock purchased on or before the usage date. Choose a later date, add eligible stock, unblock a purchase, or reduce the quantity.' using errcode='22023';
  end if;
  for r in select * from public.inventory_receipts where product_id=u.product_id and remaining>0
    and usage_blocked_at is null and public.store_receipt_purchase_date(id)<=u.activity_date
    order by received_at,fifo_sequence,id for update loop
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

-- Moving a saved treatment earlier can require a different receipt even when
-- the quantity stays the same. Release only ineligible allocations; older lots
-- keep their snapshots. The caller then resizes to its requested quantity in
-- the same transaction, rolling back every change if eligible stock is short.
create or replace function public.redate_inventory_usage(p_usage uuid,p_day date) returns void
language plpgsql security definer set search_path='' as $$
declare u public.inventory_usage; a record; v_released numeric:=0;
begin
 select * into strict u from public.inventory_usage where id=p_usage for update;
 if p_day is not distinct from u.activity_date then return; end if;
 perform 1 from public.inventory_products where id=u.product_id for update;
 if public.store_activity_is_protected(u.crop_id,u.activity_date)
    or public.store_activity_is_protected(u.crop_id,p_day) then
  raise exception 'This usage is in a closed cycle or dated on/before an outgoing nursery transfer and is protected. Choose a later date for ongoing usage.' using errcode='22023';
 end if;
 for a in select x.* from public.inventory_allocations x
   where x.usage_id=u.id and public.store_receipt_purchase_date(x.receipt_id)>p_day
   order by x.receipt_id,x.id for update loop
  update public.inventory_receipts set remaining=remaining+a.quantity where id=a.receipt_id;
  delete from public.inventory_allocations where id=a.id;
  v_released:=v_released+a.quantity;
 end loop;
 update public.inventory_usage set activity_date=p_day,quantity=quantity-v_released,
   cost=(select round(coalesce(sum(quantity*unit_cost),0),2) from public.inventory_allocations where usage_id=u.id)
   where id=u.id;
end $$;
revoke all on function public.redate_inventory_usage(uuid,date) from public,anon,authenticated;

do $$ declare body text; begin
 body:=pg_get_functiondef('public.save_pond_record_entries(uuid,boolean,jsonb)'::regprocedure);
 if position('public.redate_inventory_usage(u.id,target.date)' in body)=0 then
  if position('update public.inventory_usage set activity_date=target.date where id=u.id;' in body)=0 then
   raise exception 'Pond record date correction could not be upgraded';
  end if;
  body:=replace(body,'update public.inventory_usage set activity_date=target.date where id=u.id;',
   'perform public.redate_inventory_usage(u.id,target.date);');
  execute body;
 end if;
end $$;

notify pgrst,'reload schema';
commit;
