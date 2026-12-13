begin;

-- Archiving changes catalog visibility only. Products, receipts, allocations
-- and pond records retain their IDs and their complete historical quantities.
alter table public.inventory_products
  add column if not exists archived_at timestamptz,
  add column if not exists archived_by uuid references public.profiles(id);

create or replace function public.set_inventory_product_archived(
  p_farm uuid, p_product uuid, p_archived boolean
) returns void
language plpgsql security definer set search_path='' as $$
declare
  v_product public.inventory_products;
  v_remaining numeric;
begin
  if not public.can_add_store_stock(p_farm) then
    raise exception 'Store write access not granted.' using errcode='42501';
  end if;
  if p_archived is null then
    raise exception 'Choose whether to archive or restore the product.' using errcode='22023';
  end if;

  -- Match the purchase lock order. Corrections also lock the product before
  -- returning receipt quantities, so the balance cannot change during archive.
  perform 1 from public.farms where id=p_farm for update;
  select * into v_product from public.inventory_products
    where id=p_product and farm_id=p_farm for update;
  if not found then
    raise exception 'This product is not in your farm’s Store.' using errcode='22023';
  end if;

  if p_archived then
    select coalesce(sum(remaining),0) into v_remaining
      from public.inventory_receipts where product_id=p_product;
    if v_remaining<>0 then
      raise exception 'Only out-of-stock products can be archived.' using errcode='22023';
    end if;
    -- A retry preserves the time and actor of the original archive operation.
    update public.inventory_products
      set archived_at=clock_timestamp(), archived_by=auth.uid()
      where id=p_product and archived_at is null;
  else
    update public.inventory_products set archived_at=null, archived_by=null
      where id=p_product and (archived_at is not null or archived_by is not null);
  end if;
end $$;
revoke all on function public.set_inventory_product_archived(uuid,uuid,boolean)
  from public,anon,authenticated;
grant execute on function public.set_inventory_product_archived(uuid,uuid,boolean)
  to authenticated;

create or replace function public.restore_inventory_product_with_stock()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  -- This update locks only the product. Receipt writers already hold product
  -- locks; acquiring a farm lock here would invert the correction lock order.
  -- AFTER ensures both purchases and stock returned by edits/deletions restore
  -- a product automatically. It also covers trusted maintenance receipt writes.
  perform 1 from public.inventory_products where id=new.product_id for update;
  update public.inventory_products set archived_at=null, archived_by=null
    where id=new.product_id and (archived_at is not null or archived_by is not null);
  return new;
end $$;
revoke all on function public.restore_inventory_product_with_stock()
  from public,anon,authenticated;
drop trigger if exists inventory_product_restore_with_stock on public.inventory_receipts;
create trigger inventory_product_restore_with_stock
  after insert or update of remaining on public.inventory_receipts
  for each row when (new.remaining>0)
  execute function public.restore_inventory_product_with_stock();

-- get_inventory_stock selects p.* and intentionally retains archived products:
-- saved protocol selections and history still resolve by their original IDs.
notify pgrst,'reload schema';
commit;
