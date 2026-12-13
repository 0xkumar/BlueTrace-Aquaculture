begin;
alter table public.inventory_products add column if not exists feed_code text;
alter table public.inventory_receipts add column if not exists record_date date;
alter table public.inventory_removals add column if not exists record_date date;
-- Keep the integer field for older apps and stock. Alphanumeric product codes
-- coexist without rewriting prior products, receipts or their FIFO allocations.
do $$ declare c record; begin
 for c in select conname from pg_constraint where conrelid='public.inventory_products'::regclass
   and contype='c' and lower(pg_get_constraintdef(oid)) like '%feed_number is not null%' loop
   execute format('alter table public.inventory_products drop constraint %I',c.conname);
 end loop;
end $$;
alter table public.inventory_products drop constraint if exists store_feed_identity;
alter table public.inventory_products add constraint store_feed_identity check(
 category<>'Feed' or (brand is not null and (feed_number is not null or nullif(btrim(feed_code),'') is not null)
   and unit='kg' and package_weight in (10,15,20,25)));

create or replace function public.add_store_purchase(p_request uuid,p_farm uuid,p_category text,p_name text,
 p_brand text,p_feed_number integer,p_quantity numeric,p_unit text,p_package_weight numeric,
 p_package_unit text,p_price numeric,p_feed_code text,p_record_date date) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_product uuid; v_feed uuid; v_qty numeric; v_cost numeric; v_unit text; v_name text;
 v_payload jsonb; v_old public.inventory_receipts; v_package text; v_code text; v_brand text; v_legacy integer; v_today date;
begin
 if not public.can_add_store_stock(p_farm) then raise exception 'Store write access not granted' using errcode='42501'; end if;
 -- Serialize purchases and duplicate requests within this farm.
 perform 1 from public.farms where id=p_farm for update;
 select (now() at time zone timezone)::date into v_today from public.farms where id=p_farm;
 if p_record_date is null or p_record_date<date '2000-01-01' or p_record_date>v_today then
   raise exception 'Choose a Store date up to today' using errcode='22023'; end if;
 v_code:=btrim(p_feed_code);
 v_brand:=case lower(btrim(p_brand)) when 'avanthi' then 'Avanti' when 'avanti' then 'Avanti' when 'cp' then 'CP' when 'sandhya' then 'Sandhya' when 'devi' then 'Devi' else btrim(p_brand) end;
 v_legacy:=case when v_code ~ '^[1-5]$' then v_code::integer end;

 v_payload:=jsonb_build_array(p_farm,p_category,p_name,p_brand,p_feed_number,p_quantity,p_unit,p_package_weight,p_package_unit,p_price,p_feed_code,p_record_date);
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
   if length(coalesce(v_brand,'')) not between 1 and 100 or length(coalesce(v_code,'')) not between 1 and 32
     or v_code ~ '[[:cntrl:]]' or (p_feed_number is not null and p_feed_number is distinct from v_legacy)
     or (v_brand='Avanti' and v_code<>all(array['1','2','3','3SP','3P','3S','3M','3L']))
     or (v_brand='CP' and v_code<>all(array['7701','7702','7703','7703-S','7703-P','7704-S','7704']))
     or (v_brand='Sandhya' and v_code<>all(array['Starter 1','Starter 2','Starter 3','Grower 1','Grower 2','Grower 3','Finisher']))
     or (v_brand='Devi' and v_code<>all(array['1C','2C','2P','3SP','3MP','3P','4S','4']))
     or p_package_weight is null or p_package_weight not in (10,15,20,25) or p_unit not in ('bags','kg') then raise exception 'Check brand, feed number and bag weight'; end if;
   v_name:=v_brand||' · Feed '||v_code;
   if length(v_name)>120 then raise exception 'The brand and feed number are too long' using errcode='22023'; end if;
   v_qty:=case when p_unit='bags' then p_quantity*p_package_weight else p_quantity end;
   v_cost:=round(v_qty/p_package_weight*p_price,2); v_unit:='kg'; v_package:='bags';
   insert into public.feed_products(brand,product_name) values(v_brand,'Feed '||v_code)
     on conflict(brand,product_name) do nothing;
   select id into v_feed from public.feed_products where brand=v_brand and product_name='Feed '||v_code;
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
   insert into public.inventory_products(farm_id,category,name,brand,feed_number,feed_code,feed_product_id,unit,package_weight,package_unit)
   values(p_farm,p_category,v_name,case when p_category='Feed' then v_brand end,
     case when p_category='Feed' then v_legacy end,case when p_category='Feed' then v_code end,v_feed,v_unit,p_package_weight,v_package) returning id into v_product;
 end if;
 insert into public.inventory_receipts(id,product_id,quantity,remaining,total_cost,entered_by,request_payload,record_date)
 values(p_request,v_product,v_qty,v_qty,v_cost,auth.uid(),v_payload,p_record_date);
 return v_product;
end $$;

revoke all on function public.add_store_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric,text,date) from public,anon,authenticated;
grant execute on function public.add_store_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric,text,date) to authenticated;


create or replace function public.get_store_stock_history(p_farm uuid,p_offset integer default 0,p_limit integer default 100)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
 if p_offset is null or p_offset<0 or p_limit is null or p_limit not between 1 and 200 then
   raise exception 'Invalid history page' using errcode='22023';
 end if;
 return coalesce((select jsonb_agg(to_jsonb(h) order by h.received_at desc,h.fifo_sequence desc,h.id desc) from (
   select r.id,r.product_id,r.quantity,r.previous_quantity,r.quantity_after,r.received_at,r.record_date,r.fifo_sequence,
     r.entered_by,coalesce(r.actor_name_snapshot,nullif(btrim(actor.full_name),''),'Name not recorded') actor_name,
     r.actor_role_snapshot actor_role,p.name,p.category,p.unit,p.brand,p.feed_number,p.feed_code,p.package_weight,p.package_unit
   from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
     left join public.profiles actor on actor.id=r.entered_by
   where p.farm_id=p_farm order by r.received_at desc,r.fifo_sequence desc,r.id desc
   limit p_limit offset p_offset
 ) h),'[]'::jsonb);
end $$;
revoke all on function public.get_store_stock_history(uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.get_store_stock_history(uuid,integer,integer) to authenticated;


create or replace function public.remove_inventory_stock_dated(p_request uuid,p_farm uuid,p_product uuid,p_quantity numeric,p_unit text,p_record_date date)
returns void language plpgsql security definer set search_path='' as $$
declare old public.inventory_removals; today date;
begin
 if not public.owns_inventory_farm(p_farm) then raise exception 'Only the farm owner can remove stock' using errcode='42501'; end if;
 perform 1 from public.farms where id=p_farm for update;
 select (now() at time zone timezone)::date into today from public.farms where id=p_farm;
 if p_record_date is null or p_record_date<date '2000-01-01' or p_record_date>today then
   raise exception 'Choose a Store date up to today' using errcode='22023'; end if;
 select * into old from public.inventory_removals where id=p_request;
 if found and old.record_date is distinct from p_record_date then
   raise exception 'This removal was already saved with a different date' using errcode='22023'; end if;
 perform public.remove_inventory_stock(p_request,p_farm,p_product,p_quantity,p_unit);
 update public.inventory_removals set record_date=p_record_date where id=p_request;
end $$;
revoke all on function public.remove_inventory_stock_dated(uuid,uuid,uuid,numeric,text,date) from public,anon;
grant execute on function public.remove_inventory_stock_dated(uuid,uuid,uuid,numeric,text,date) to authenticated;

notify pgrst,'reload schema';
commit;
