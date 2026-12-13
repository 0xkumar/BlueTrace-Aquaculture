begin;
-- The visible Total is the balance at the latest restock, not lifetime purchases.
-- Purchase quantities and their original costs remain in inventory_receipts.
alter table public.inventory_receipts add column if not exists fifo_sequence bigint generated always as identity;
alter table public.inventory_receipts alter column received_at set default clock_timestamp();
create table if not exists public.inventory_stock_totals (
  product_id uuid primary key references public.inventory_products(id),
  quantity numeric(14,3) not null check(quantity>=0)
);
alter table public.inventory_stock_totals enable row level security;
drop policy if exists inventory_stock_totals_read on public.inventory_stock_totals;
create policy inventory_stock_totals_read on public.inventory_stock_totals for select to authenticated
  using(exists(select 1 from public.inventory_products p where p.id=product_id and public.is_farm_member(p.farm_id)));
revoke all on public.inventory_stock_totals from public,anon,authenticated;
grant select on public.inventory_stock_totals to authenticated;
-- Initialise existing balances once. Re-running this update never resets a total.
insert into public.inventory_stock_totals(product_id,quantity)
 select p.id,coalesce(sum(r.remaining),0) from public.inventory_products p
 left join public.inventory_receipts r on r.product_id=p.id group by p.id
 on conflict(product_id) do nothing;
create or replace function public.reset_store_total_after_purchase() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 -- Purchases already hold the farm and selected product locks. All package
 -- variants displayed under the same product name receive a fresh baseline.
 insert into public.inventory_stock_totals(product_id,quantity)
 select p.id,coalesce(sum(r.remaining),0) from public.inventory_products p
 join public.inventory_products target on target.id=new.product_id
 left join public.inventory_receipts r on r.product_id=p.id
 where p.farm_id=target.farm_id and p.category=target.category
   and lower(p.name)=lower(target.name) and p.unit=target.unit group by p.id
 on conflict(product_id) do update set quantity=excluded.quantity;
 return new;
end $$;
revoke all on function public.reset_store_total_after_purchase() from public,anon,authenticated;
drop trigger if exists inventory_restock_total on public.inventory_receipts;
create trigger inventory_restock_total after insert on public.inventory_receipts
 for each row execute function public.reset_store_total_after_purchase();

create or replace function public.get_inventory_stock(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.category,s.name) from (
 select p.*,greatest(coalesce(t.quantity,0),coalesce(sum(r.remaining),0)) total,
   coalesce(sum(r.remaining),0) remaining,coalesce(sum(r.quantity),0) purchased_total
 from public.inventory_products p left join public.inventory_receipts r on r.product_id=p.id
 left join public.inventory_stock_totals t on t.product_id=p.id
 where p.farm_id=p_farm group by p.id,t.quantity) s),'[]'::jsonb);
end $$;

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
     insert into public.inventory_allocations(usage_id,receipt_id,quantity,unit_cost) values(u.id,r.id,take,r.total_cost/r.quantity);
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
      values(p_request,lot.id,take,lot.total_cost/lot.quantity);
    update public.inventory_receipts set remaining=remaining-take where id=lot.id;
    v_cost:=v_cost+take*lot.total_cost/lot.quantity;
    delta:=delta-take;
    exit when delta=0;
  end loop;
  update public.inventory_removals set cost=round(v_cost,2) where id=p_request;
end $$;
revoke all on function public.remove_inventory_stock(uuid,uuid,uuid,numeric,text) from public,anon;
grant execute on function public.remove_inventory_stock(uuid,uuid,uuid,numeric,text) to authenticated;

create or replace function public.get_inventory_crop_usage(p_crop uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.pond_crop_cycles; tz text;
begin
 select * into c from public.pond_crop_cycles where id=p_crop;
 if c.id is null or not public.can_view_pond_financials(c.pond_id) then raise exception 'Financial access not granted' using errcode='42501'; end if;
 select f.timezone into tz from public.ponds p join public.farms f on f.id=p.farm_id where p.id=c.pond_id;
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.activity_date desc,s.name) from (
 select e.feed_date activity_date, coalesce(ip.name,fp.brand||' '||fp.product_name) name,'Feed' source,'kg' unit,
   sum(e.quantity_kg) quantity,sum(e.cost_snapshot) cost,ip.package_weight,ip.package_unit,
   e.inventory_product_id is not null from_inventory,'Feed' category,
   coalesce(ip.brand,nullif(fp.brand,'')) brand,coalesce(ip.feed_number,case when fp.product_name ~ '^Feed [1-5]$' then right(fp.product_name,1)::integer end) feed_number, bool_or(e.cost_snapshot is null) has_unpriced
 from public.pond_feed_entries e join public.feed_products fp on fp.id=e.feed_product_id
 left join public.inventory_products ip on ip.id=e.inventory_product_id
 where e.pond_id=c.pond_id and e.feed_date>=c.stocking_date and (c.closed_at is null or e.feed_date<=(c.closed_at at time zone tz)::date)
 group by e.feed_date,ip.name,fp.brand,fp.product_name,ip.package_weight,ip.package_unit,e.inventory_product_id,ip.brand,ip.feed_number
 union all
 select coalesce(e.treatment_date,(e.application_date at time zone tz)::date),e.display_name_snapshot,'Treatment',e.unit,e.quantity,e.amount,
   ip.package_weight,ip.package_unit,e.inventory_product_id is not null,
   coalesce(ip.category,'Other'),null::text,null::integer,e.amount is null
 from public.pond_application_entries e left join public.inventory_products ip on ip.id=e.inventory_product_id
 where e.pond_id=c.pond_id and coalesce(e.treatment_date,(e.application_date at time zone tz)::date)>=c.stocking_date
   and (c.closed_at is null or coalesce(e.treatment_date,(e.application_date at time zone tz)::date)<=(c.closed_at at time zone tz)::date)
 ) s),'[]'::jsonb);
end $$;


-- Crop-specific expenses, including closed crops and nursery financial shares.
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
 into expenses from public.manual_expenses e where e.pond_id=c.pond_id and e.expense_date<=finish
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
revoke all on function public.get_store_crop_report(uuid) from public,anon;
grant execute on function public.get_store_crop_report(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
