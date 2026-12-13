-- One normalized Store product name per farm, across every category.
-- Keep receipt quantities, allocations and costs; disambiguate development
-- duplicates with numbered names instead of rewriting their package sizes.
begin;
create or replace function public.normalize_store_product_name(p_name text)
returns text language sql immutable strict set search_path='' as $$
 select btrim(regexp_replace(replace(p_name,chr(160),' '),'[[:space:]]+',' ','g'))
$$;
create or replace function public.store_product_name_key(p_name text)
returns text language sql immutable strict set search_path='' as $$
 select lower(public.normalize_store_product_name(p_name))
$$;
create or replace function public.canonical_store_feed_brand(p_brand text)
returns text language sql immutable strict set search_path='' as $$
 select case public.store_product_name_key(p_brand)
   when 'avanthi' then 'Avanti' when 'avanti' then 'Avanti'
   when 'cp' then 'CP' when 'sandhya' then 'Sandhya' when 'devi' then 'Devi'
   else public.normalize_store_product_name(p_brand) end
$$;
revoke all on function public.normalize_store_product_name(text),
 public.store_product_name_key(text),public.canonical_store_feed_brand(text) from public,anon,authenticated;

lock table public.inventory_products in access exclusive mode;
drop trigger if exists store_product_definition_guard on public.inventory_products;
drop index if exists public.inventory_product_identity;
drop index if exists public.store_product_farm_name_unique;
create temporary table store_identity_seen(farm uuid,key text,primary key(farm,key)) on commit drop;
do $$
declare p record; v_name text; v_base text; v_brand text; v_code text; v_code_base text;
 v_feed uuid; v_suffix text; v_n integer;
begin
 for p in select * from public.inventory_products order by created_at,id loop
   if p.category='Feed' then
     v_brand:=public.canonical_store_feed_brand(p.brand);
     v_code_base:=public.normalize_store_product_name(coalesce(p.feed_code,p.feed_number::text));
     v_code:=v_code_base;
     v_base:=v_brand||' · Feed '||v_code;
   else
     v_base:=public.normalize_store_product_name(p.name);
   end if;
   v_name:=v_base; v_n:=1;
   while exists(select 1 from store_identity_seen where farm=p.farm_id
     and key=public.store_product_name_key(v_name)) loop
     v_n:=v_n+1; v_suffix:=' ('||v_n||')';
     if p.category='Feed' then
       v_code:=left(v_code_base,least(32-length(v_suffix),120-length(v_brand)-8-length(v_suffix)))||v_suffix;
       v_name:=v_brand||' · Feed '||v_code;
     else
       v_name:=left(v_base,120-length(v_suffix))||v_suffix;
     end if;
   end loop;
   insert into store_identity_seen values(p.farm_id,public.store_product_name_key(v_name));
   if p.category='Feed' then
     insert into public.feed_products(brand,product_name) values(v_brand,'Feed '||v_code)
       on conflict(brand,product_name) do nothing;
     select id into v_feed from public.feed_products where brand=v_brand and product_name='Feed '||v_code;
     update public.inventory_products set name=v_name,brand=v_brand,feed_code=v_code,
       feed_number=case when v_code ~ '^[1-5]$' then v_code::integer end,feed_product_id=v_feed where id=p.id;
   else
     update public.inventory_products set name=v_name where id=p.id;
   end if;
 end loop;
end $$;
create unique index inventory_product_identity on public.inventory_products
 (farm_id,category,lower(name),unit,coalesce(package_weight,0),coalesce(package_unit,''));
create unique index store_product_farm_name_unique on public.inventory_products
 (farm_id,public.store_product_name_key(name));

create or replace function public.guard_store_product_definition()
returns trigger language plpgsql security definer set search_path='' as $$
declare saved public.inventory_products;
begin
 if tg_op='UPDATE' then
   if row(new.farm_id,new.category,new.name,new.brand,new.feed_number,new.feed_code,
       new.feed_product_id,new.unit,new.package_weight,new.package_unit)
     is distinct from row(old.farm_id,old.category,old.name,old.brand,old.feed_number,old.feed_code,
       old.feed_product_id,old.unit,old.package_weight,old.package_unit) then
     raise exception 'Saved product details are fixed. Only the purchase date, quantity and price can change.' using errcode='22023';
   end if;
   return new;
 end if;
 perform 1 from public.farms where id=new.farm_id for update;
 new.name:=public.normalize_store_product_name(new.name);
 select * into saved from public.inventory_products where farm_id=new.farm_id
   and public.store_product_name_key(name)=public.store_product_name_key(new.name);
 if found then
   raise exception 'This product already exists in %. Use Add Existing Product with its saved packaging, weight and unit.',saved.category using errcode='22023';
 end if;
 return new;
end $$;
revoke all on function public.guard_store_product_definition() from public,anon,authenticated;
create trigger store_product_definition_guard before insert or update of
 farm_id,category,name,brand,feed_number,feed_code,feed_product_id,unit,package_weight,package_unit
 on public.inventory_products for each row execute function public.guard_store_product_definition();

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
 v_code:=public.normalize_store_product_name(p_feed_code);
 v_brand:=public.canonical_store_feed_brand(p_brand);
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
     or v_code ~ '[[:cntrl:]]' or lower(v_code) in ('enter manually','__manual__') or (p_feed_number is not null and p_feed_number is distinct from v_legacy)
     or p_package_weight is null or p_package_weight<=0 or p_unit not in ('bags','kg') then raise exception 'Check brand, feed number and bag weight'; end if;
   v_name:=v_brand||' · Feed '||v_code;
   if length(v_name)>120 then raise exception 'The brand and feed number are too long' using errcode='22023'; end if;
   v_qty:=case when p_unit='bags' then p_quantity*p_package_weight else p_quantity end;
   v_cost:=round(v_qty/p_package_weight*p_price,2); v_unit:='kg'; v_package:='bags';
   insert into public.feed_products(brand,product_name) values(v_brand,'Feed '||v_code)
     on conflict(brand,product_name) do nothing;
   select id into v_feed from public.feed_products where brand=v_brand and product_name='Feed '||v_code;
 else
   v_name:=public.normalize_store_product_name(p_name);
   if length(coalesce(v_name,'')) not between 1 and 120 then raise exception 'Enter a product name'; end if;
   if p_category in ('Probiotics','Minerals') and p_unit<>'L' and p_package_weight is null then raise exception 'Enter the weight of each package in kg'; end if;
   if p_package_weight is not null and p_unit not in ('kg','L','packets','bags','bottles','units') then raise exception 'Choose kg or packaged units'; end if;
   v_qty:=case when p_package_weight is not null and p_unit not in ('kg','L') then p_quantity*p_package_weight else p_quantity end;
   v_unit:=case when p_package_weight is not null and p_unit<>'L' then 'kg' else btrim(p_unit) end;
   v_package:=case when p_package_weight is null then null else coalesce(nullif(btrim(p_package_unit),''),'units') end;
   if v_package is not null and (length(v_package) not between 1 and 24 or v_package ~ '[[:cntrl:]]' or lower(v_package) in ('enter manually','__manual__')) then raise exception 'Choose a package unit'; end if;
   v_cost:=p_price;
 end if;
 if p_category='Feed' and v_qty<>round(v_qty,3) then
   raise exception 'Converted stock quantity must have up to 3 decimals' using errcode='22023'; end if;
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
    v_brand:=public.canonical_store_feed_brand(p_product->>'brand');
    v_code:=public.normalize_store_product_name(p_product->>'feed_code');
    if length(coalesce(v_brand,'')) not between 1 and 100 or length(coalesce(v_code,'')) not between 1 and 32
      or v_code ~ '[[:cntrl:]]' or lower(v_code) in ('enter manually','__manual__')
      or v_weight is null or v_weight<=0 or p_unit not in ('bags','kg') then
      raise exception 'Check brand, feed number and bag weight' using errcode='22023'; end if;
    v_name:=v_brand||' · Feed '||v_code; v_unit:='kg';v_package:='bags';
    v_legacy:=case when v_code ~ '^[1-5]$' then v_code::integer end;
    insert into public.feed_products(brand,product_name) values(v_brand,'Feed '||v_code) on conflict(brand,product_name) do nothing;
    select id into v_feed from public.feed_products where brand=v_brand and product_name='Feed '||v_code;
  else
    v_name:=public.normalize_store_product_name(p_product->>'name');
    if v_category in ('Probiotics','Minerals') and p_unit<>'L' and v_weight is null then
      raise exception 'Enter the weight of each package in kg' using errcode='22023'; end if;
    if v_weight is not null and p_unit not in ('kg','L','packets','bags','bottles','units') then
      raise exception 'Choose kg or packaged units' using errcode='22023'; end if;
    v_unit:=case when v_weight is not null and p_unit<>'L' then 'kg' else btrim(p_unit) end;
    v_package:=case when v_weight is not null then coalesce(nullif(btrim(p_product->>'package_unit'),''),'units') end;
    if v_package is not null and (length(v_package) not between 1 and 24 or v_package ~ '[[:cntrl:]]' or lower(v_package) in ('enter manually','__manual__')) then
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
   v_name:=public.canonical_store_feed_brand(p_brand)||' · Feed '||p_feed_number;
   v_qty:=case when p_unit='bags' then p_quantity*p_package_weight else p_quantity end;
   v_cost:=round(v_qty/p_package_weight*p_price,2); v_unit:='kg'; v_package:='bags';
   insert into public.feed_products(brand,product_name) values(public.canonical_store_feed_brand(p_brand),'Feed '||p_feed_number)
     on conflict(brand,product_name) do nothing;
   select id into v_feed from public.feed_products where brand=public.canonical_store_feed_brand(p_brand) and product_name='Feed '||p_feed_number;
 else
   v_name:=public.normalize_store_product_name(p_name);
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
   values(p_farm,p_category,v_name,case when p_category='Feed' then public.canonical_store_feed_brand(p_brand) end,
     case when p_category='Feed' then p_feed_number end,v_feed,v_unit,p_package_weight,v_package) returning id into v_product;
 end if;
 insert into public.inventory_receipts(id,product_id,quantity,remaining,total_cost,entered_by,request_payload)
 values(p_request,v_product,v_qty,v_qty,v_cost,auth.uid(),v_payload);
 return v_product;
end $$;

revoke all on function public.add_inventory_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric) from public,anon,authenticated;
grant execute on function public.add_inventory_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric) to authenticated;
notify pgrst,'reload schema';
commit;
