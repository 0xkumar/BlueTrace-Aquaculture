begin;
-- Removals are farm adjustments, separate from pond usage and purchase history.
create table if not exists public.inventory_removals (
  id uuid primary key,
  product_id uuid not null references public.inventory_products(id),
  quantity numeric(14,3) not null check(quantity>0),
  cost numeric(14,2) not null check(cost>=0),
  entered_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  request_payload jsonb not null
);
create table if not exists public.inventory_removal_allocations (
  id bigint generated always as identity primary key,
  removal_id uuid not null references public.inventory_removals(id),
  receipt_id uuid not null references public.inventory_receipts(id),
  quantity numeric(14,3) not null check(quantity>0),
  unit_cost numeric(30,12) not null check(unit_cost>=0)
);
create index if not exists inventory_removals_product on public.inventory_removals(product_id);
alter table public.inventory_removals enable row level security;
alter table public.inventory_removal_allocations enable row level security;
drop policy if exists inventory_removals_read on public.inventory_removals;
create policy inventory_removals_read on public.inventory_removals for select to authenticated
  using(exists(select 1 from public.inventory_products p where p.id=product_id and public.owns_inventory_farm(p.farm_id)));
drop policy if exists inventory_removal_allocations_read on public.inventory_removal_allocations;
create policy inventory_removal_allocations_read on public.inventory_removal_allocations for select to authenticated
  using(exists(select 1 from public.inventory_removals r where r.id=removal_id));
revoke all on public.inventory_removals,public.inventory_removal_allocations from public,anon,authenticated;
grant select on public.inventory_removals,public.inventory_removal_allocations to authenticated;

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
  for lot in select * from public.inventory_receipts where product_id=item.id and remaining>0 order by received_at,id for update loop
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
notify pgrst,'reload schema';
commit;
