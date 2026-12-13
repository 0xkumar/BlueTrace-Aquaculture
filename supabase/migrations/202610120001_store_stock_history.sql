-- Immutable stock-addition history. Existing receipts keep unknown balances null.
begin;
alter table public.inventory_receipts
  add column if not exists previous_quantity numeric(14,3),
  add column if not exists quantity_after numeric(14,3),
  add column if not exists actor_name_snapshot text,
  add column if not exists actor_role_snapshot text;

create or replace function public.can_add_store_stock(p_farm uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select public.owns_inventory_farm(p_farm) or (public.is_farm_member(p_farm) and exists(
   select 1 from public.farm_members m where m.farm_id=p_farm and m.user_id=auth.uid()
     and m.status='ACTIVE' and m.role='MANAGER'
     -- Older installations store the permission on the claimed invitation.
     -- Row-to-JSON avoids referencing a column that may not exist. A current
     -- membership permission takes precedence over any historical invitation.
     and coalesce(to_jsonb(m)->>'default_permission_level',(
       select i.permission_level from public.farm_invitations i
       where i.farm_id=m.farm_id and i.claimed_by=m.user_id and i.status='CLAIMED'
       order by i.claimed_at desc nulls last,i.created_at desc,i.id desc limit 1
     ),'READ')='WRITE'))
$$;
revoke all on function public.can_add_store_stock(uuid) from public,anon,authenticated;
grant execute on function public.can_add_store_stock(uuid) to authenticated;

create or replace function public.snapshot_store_addition() returns trigger
language plpgsql security definer set search_path='' as $$
declare product public.inventory_products; actor_role text;
begin
 select * into strict product from public.inventory_products where id=new.product_id;
 perform id from public.inventory_products p where p.farm_id=product.farm_id
   and p.category=product.category and lower(p.name)=lower(product.name)
   and p.unit=product.unit order by p.id for update;
 select coalesce(sum(r.remaining),0) into new.previous_quantity
   from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
   where p.farm_id=product.farm_id and p.category=product.category
     and lower(p.name)=lower(product.name) and p.unit=product.unit;
 new.quantity_after:=new.previous_quantity+new.quantity;
 new.received_at:=clock_timestamp();
 select coalesce(nullif(btrim(full_name),''),'Name not recorded') into new.actor_name_snapshot
   from public.profiles where id=new.entered_by;
 if exists(select 1 from public.farms where id=product.farm_id and owner_user_id=new.entered_by) then
   actor_role:='OWNER';
 else
   select role::text into actor_role from public.farm_members
     where farm_id=product.farm_id and user_id=new.entered_by and status='ACTIVE';
 end if;
 new.actor_role_snapshot:=actor_role;
 return new;
end $$;
revoke all on function public.snapshot_store_addition() from public,anon,authenticated;
drop trigger if exists inventory_addition_snapshot on public.inventory_receipts;
create trigger inventory_addition_snapshot before insert on public.inventory_receipts
 for each row execute function public.snapshot_store_addition();

create or replace function public.add_inventory_purchase(p_request uuid,p_farm uuid,p_category text,p_name text,
 p_brand text,p_feed_number integer,p_quantity numeric,p_unit text,p_package_weight numeric,
 p_package_unit text,p_price numeric) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_product uuid; v_feed uuid; v_qty numeric; v_cost numeric; v_unit text; v_name text;
 v_payload jsonb; v_old public.inventory_receipts; v_package text;
begin
 if not public.can_add_store_stock(p_farm) then raise exception 'Store write access not granted' using errcode='42501'; end if;
 -- Serialize purchases and duplicate requests within this farm.
 perform 1 from public.farms where id=p_farm for update;
 v_payload:=jsonb_build_array(p_farm,p_category,p_name,p_brand,p_feed_number,p_quantity,p_unit,p_package_weight,p_package_unit,p_price);
 select * into v_old from public.inventory_receipts where id=p_request;
 if found then
   if v_old.entered_by<>auth.uid() or v_old.request_payload<>v_payload then raise exception 'Purchase request already used'; end if;
   return v_old.product_id;
 end if;
 if p_request is null or p_category not in ('Feed','Probiotics','Minerals','Chemicals','Supplements','Other')
   or p_category is null or p_quantity is null or p_quantity<=0 or p_quantity>999999999
   or p_quantity<>round(p_quantity,3) or p_price is null or p_price<0 or p_price>999999999999.99
   or p_price<>round(p_price,2) or length(btrim(coalesce(p_unit,''))) not between 1 and 24
   or (p_package_weight is not null and (p_package_weight<=0 or p_package_weight>999999999 or p_package_weight<>round(p_package_weight,3))) then
   raise exception 'Check quantity, unit, weight and price' using errcode='22023';
 end if;
 if p_category='Feed' then
   if length(btrim(coalesce(p_brand,''))) not between 1 and 100 or p_feed_number is null or p_feed_number not between 1 and 5
     or p_package_weight is null or p_package_weight not in (10,15,20,25) or p_unit not in ('bags','kg') then raise exception 'Check brand, feed number and bag weight'; end if;
   v_name:=btrim(p_brand)||' · Feed '||p_feed_number;
   v_qty:=case when p_unit='bags' then p_quantity*p_package_weight else p_quantity end;
   v_cost:=round(v_qty/p_package_weight*p_price,2); v_unit:='kg'; v_package:='bags';
   insert into public.feed_products(brand,product_name) values(btrim(p_brand),'Feed '||p_feed_number)
     on conflict(brand,product_name) do nothing;
   select id into v_feed from public.feed_products where brand=btrim(p_brand) and product_name='Feed '||p_feed_number;
 else
   v_name:=btrim(p_name);
   if length(coalesce(v_name,'')) not between 1 and 120 then raise exception 'Enter a product name'; end if;
   if p_category in ('Probiotics','Minerals') and p_package_weight is null then raise exception 'Enter the weight of each package in kg'; end if;
   if p_package_weight is not null and p_unit not in ('kg','packets','bags','bottles','units') then raise exception 'Choose kg or packaged units'; end if;
   v_qty:=case when p_package_weight is not null and p_unit<>'kg' then p_quantity*p_package_weight else p_quantity end;
   v_unit:=case when p_package_weight is not null then 'kg' else btrim(p_unit) end;
   v_package:=case when p_package_weight is null then null else coalesce(nullif(btrim(p_package_unit),''),'units') end;
   if v_package is not null and v_package not in ('packets','bags','bottles','units') then raise exception 'Choose a package unit'; end if;
   v_cost:=p_price;
 end if;
 if v_qty>99999999999.999 or v_cost>999999999999.99 then raise exception 'Quantity or cost is too large'; end if;
 -- Hold all package variants of this product in a consistent order. Feed and
 -- removal writers use these same product locks before changing receipt balances.
 perform id from public.inventory_products where farm_id=p_farm and category=p_category
   and lower(name)=lower(v_name) and unit=v_unit order by id for update;
 select id into v_product from public.inventory_products where farm_id=p_farm and category=p_category
   and lower(name)=lower(v_name) and unit=v_unit and coalesce(package_weight,0)=coalesce(p_package_weight,0)
   and coalesce(package_unit,'')=coalesce(v_package,'') for update;
 if v_product is null then
   insert into public.inventory_products(farm_id,category,name,brand,feed_number,feed_product_id,unit,package_weight,package_unit)
   values(p_farm,p_category,v_name,case when p_category='Feed' then btrim(p_brand) end,
     case when p_category='Feed' then p_feed_number end,v_feed,v_unit,p_package_weight,v_package) returning id into v_product;
 end if;
 insert into public.inventory_receipts(id,product_id,quantity,remaining,total_cost,entered_by,request_payload)
 values(p_request,v_product,v_qty,v_qty,v_cost,auth.uid(),v_payload);
 return v_product;
end $$;

revoke all on function public.add_inventory_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric) from public,anon,authenticated;
grant execute on function public.add_inventory_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric) to authenticated;

create or replace function public.get_store_access(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
 return jsonb_build_object('can_add',public.can_add_store_stock(p_farm),'can_remove',public.owns_inventory_farm(p_farm));
end $$;
revoke all on function public.get_store_access(uuid) from public,anon,authenticated;
grant execute on function public.get_store_access(uuid) to authenticated;

create or replace function public.get_store_stock_history(p_farm uuid,p_offset integer default 0,p_limit integer default 100)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
 if p_offset is null or p_offset<0 or p_limit is null or p_limit not between 1 and 200 then
   raise exception 'Invalid history page' using errcode='22023';
 end if;
 return coalesce((select jsonb_agg(to_jsonb(h) order by h.received_at desc,h.fifo_sequence desc,h.id desc) from (
   select r.id,r.product_id,r.quantity,r.previous_quantity,r.quantity_after,r.received_at,r.fifo_sequence,
     r.entered_by,coalesce(r.actor_name_snapshot,nullif(btrim(actor.full_name),''),'Name not recorded') actor_name,
     r.actor_role_snapshot actor_role,p.name,p.category,p.unit,p.brand,p.feed_number,p.package_weight,p.package_unit
   from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
     left join public.profiles actor on actor.id=r.entered_by
   where p.farm_id=p_farm order by r.received_at desc,r.fifo_sequence desc,r.id desc
   limit p_limit offset p_offset
 ) h),'[]'::jsonb);
end $$;
revoke all on function public.get_store_stock_history(uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.get_store_stock_history(uuid,integer,integer) to authenticated;
create or replace function public.get_store_batch_usage(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  c record;
  report jsonb;
  result jsonb := '[]'::jsonb;
  v_cost numeric;
  v_revenue numeric;
  v_overlap boolean;
  v_unpriced_harvest boolean;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Farm access not granted' using errcode='42501';
  end if;
  for c in
    select crop.*,p.name pond_name,f.timezone
      from public.pond_crop_cycles crop
      join public.ponds p on p.id=crop.pond_id
      join public.farms f on f.id=p.farm_id
      where p.farm_id=p_farm and public.can_view_pond_financials(p.id)
      order by crop.batch_month desc nulls last,p.name,crop.stocking_date,crop.id
  loop
    -- Use precisely the same recorded costs as the cycle detail page, including
    -- manual costs and signed nursery allocations. No estimated allowance.
    report := public.get_store_crop_report(c.id);
    select coalesce(sum((r->>'cost')::numeric),0) into v_cost
      from jsonb_array_elements(report->'rows') r;
    select v_cost+coalesce(sum(value::numeric),0) into v_cost
      from jsonb_each_text(report->'expenses');
    select v_cost+coalesce(sum(value::numeric),0) into v_cost
      from jsonb_each_text(report->'transfers');

    -- Quick Input harvests already identify their crop. Completed buyer harvests
    -- use this crop's dates. Follow the existing pond history overlap policy:
    -- keep Quick Input revenue on dates present in both sources and flag review.
    select coalesce(sum(h.total_price),0),coalesce(bool_or(h.total_price is null),false)
      into v_revenue,v_unpriced_harvest
      from public.pond_harvest_records h where h.crop_id=c.id;
    select exists(
      select 1 from public.harvests h
      where h.pond_id=c.pond_id and h.status='COMPLETED'
        and h.harvest_date>=c.stocking_date
        and h.harvest_date<=(report->>'end_date')::date
        and exists(select 1 from public.pond_harvest_records q
          where q.crop_id=c.id and q.harvest_date=h.harvest_date)
    ) into v_overlap;
    select v_revenue+coalesce(sum(f.revenue),0) into v_revenue
      from public.harvests h join public.harvest_finalizations f on f.harvest_id=h.id
      where h.pond_id=c.pond_id and h.status='COMPLETED'
        and h.harvest_date>=c.stocking_date
        and h.harvest_date<=(report->>'end_date')::date
        and not exists(select 1 from public.pond_harvest_records q
          where q.crop_id=c.id and q.harvest_date=h.harvest_date);

    result := result || jsonb_build_array(jsonb_build_object(
      'id',c.id,'pond_id',c.pond_id,'pond_name',c.pond_name,
      'stocking_date',c.stocking_date,'closed_at',c.closed_at,
      'batch_month',c.batch_month,'feed_kg',coalesce((select sum((r->>'quantity')::numeric) from jsonb_array_elements(report->'rows') r where r->>'source'='Feed'),0),'total_cost',round(v_cost,2),
      'revenue',round(v_revenue,2),
      'has_unpriced',exists(select 1 from jsonb_array_elements(report->'rows') r
        where r->>'cost' is null or coalesce((r->>'has_unpriced')::boolean,false)),
      'has_unpriced_harvest',v_unpriced_harvest,
      'has_overlapping_harvests',v_overlap));
  end loop;
  return result;
end $$;
notify pgrst,'reload schema';
commit;
