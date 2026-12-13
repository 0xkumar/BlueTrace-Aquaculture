begin;
-- Farm stock persists independently of crop cycles. Receipt lots preserve FIFO costs.
create table public.inventory_products (
  id uuid primary key default gen_random_uuid(), farm_id uuid not null references public.farms(id),
  category text not null check(category in ('Feed','Probiotics','Minerals','Chemicals','Supplements','Other')),
  name text not null check(length(btrim(name)) between 1 and 120),
  brand text, feed_number integer check(feed_number between 1 and 5),
  feed_product_id uuid references public.feed_products(id),
  unit text not null check(length(btrim(unit)) between 1 and 24),
  package_weight numeric(12,3) check(package_weight>0), package_unit text,
  created_at timestamptz not null default now(),
  check(category<>'Feed' or (brand is not null and feed_number is not null and unit='kg' and package_weight in (10,15,20,25)))
);
create unique index inventory_product_identity on public.inventory_products
  (farm_id,category,lower(name),unit,coalesce(package_weight,0),coalesce(package_unit,''));
create table public.inventory_receipts (
  id uuid primary key, product_id uuid not null references public.inventory_products(id),
  quantity numeric(14,3) not null check(quantity>0), remaining numeric(14,3) not null,
  total_cost numeric(14,2) not null check(total_cost>=0),
  received_at timestamptz not null default now(), entered_by uuid not null references public.profiles(id),
  request_payload jsonb not null, check(remaining between 0 and quantity)
);
create index inventory_receipt_fifo on public.inventory_receipts(product_id,received_at,id);
create table public.inventory_usage (
  id uuid primary key default gen_random_uuid(), product_id uuid not null references public.inventory_products(id),
  pond_id uuid not null references public.ponds(id), crop_id uuid not null references public.pond_crop_cycles(id),
  activity_date date not null, source text not null check(source in ('Feed','Treatment')),
  source_key text not null unique, quantity numeric(14,3) not null default 0 check(quantity>=0),
  cost numeric(14,2) not null default 0 check(cost>=0),
  entered_by uuid not null references public.profiles(id), created_at timestamptz not null default now()
);
create index inventory_usage_crop on public.inventory_usage(crop_id,activity_date);
create table public.inventory_allocations (
  id bigint generated always as identity primary key,
  usage_id uuid not null references public.inventory_usage(id) on delete cascade,
  receipt_id uuid not null references public.inventory_receipts(id),
  quantity numeric(14,3) not null check(quantity>0), unit_cost numeric(30,12) not null check(unit_cost>=0)
);
alter table public.pond_feed_entries add column inventory_product_id uuid references public.inventory_products(id);
alter table public.pond_application_entries add column inventory_product_id uuid references public.inventory_products(id);
grant select(inventory_product_id) on public.pond_feed_entries to authenticated;
-- Retain existing values and dependencies, and allow exact lot costs instead of a rounded unit price.
alter table public.pond_feed_entries alter column cost_snapshot drop expression;

create function public.owns_inventory_farm(p_farm uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select public.has_app_data_access() and exists(select 1 from public.farms
 where id=p_farm and owner_user_id=auth.uid() and archived_at is null)
$$;
alter table public.inventory_products enable row level security;
alter table public.inventory_receipts enable row level security;
alter table public.inventory_usage enable row level security;
alter table public.inventory_allocations enable row level security;
create policy inventory_products_read on public.inventory_products for select to authenticated using(public.is_farm_member(farm_id));
create policy inventory_receipts_read on public.inventory_receipts for select to authenticated using(exists(select 1 from public.inventory_products p where p.id=product_id and public.owns_inventory_farm(p.farm_id)));
create policy inventory_usage_read on public.inventory_usage for select to authenticated using(public.can_view_pond_financials(pond_id));
create policy inventory_allocations_read on public.inventory_allocations for select to authenticated using(exists(select 1 from public.inventory_usage u where u.id=usage_id and public.can_view_pond_financials(u.pond_id)));
revoke all on public.inventory_products,public.inventory_receipts,public.inventory_usage,public.inventory_allocations from anon,authenticated;
grant select on public.inventory_products,public.inventory_receipts,public.inventory_usage,public.inventory_allocations to authenticated;

create function public.add_inventory_purchase(p_request uuid,p_farm uuid,p_category text,p_name text,
 p_brand text,p_feed_number integer,p_quantity numeric,p_unit text,p_package_weight numeric,
 p_package_unit text,p_price numeric) returns uuid
language plpgsql security definer set search_path='' as $$
declare v_product uuid; v_feed uuid; v_qty numeric; v_cost numeric; v_unit text; v_name text;
 v_payload jsonb; v_old public.inventory_receipts; v_package text;
begin
 if not public.owns_inventory_farm(p_farm) then raise exception 'Only the farm owner can add stock' using errcode='42501'; end if;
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

-- Private helper. Callers must hold the pond and product locks. Corrections consume only
-- the increase, or release the latest allocations first, preserving the retained costs.
create function public.resize_inventory_usage(p_usage uuid,p_quantity numeric) returns numeric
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
   for r in select * from public.inventory_receipts where product_id=u.product_id and remaining>0 order by received_at,id for update loop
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

create function public.guard_inventory_activity() returns trigger
language plpgsql set search_path='' as $$
begin
 if coalesce(current_setting('aqualedger.inventory_write',true),'')<>'yes' then
   if (tg_op<>'INSERT' and old.inventory_product_id is not null)
     or (tg_op<>'DELETE' and new.inventory_product_id is not null) then
     raise exception 'Edit inventory feed through Quick Input to keep stock and costs correct';
   end if;
 end if;
 if tg_op='DELETE' then return old; end if;
 if tg_table_name='pond_feed_entries' and new.inventory_product_id is null then
   new.cost_snapshot:=round(new.quantity_kg*new.unit_price_snapshot,2);
 end if;
 return new;
end $$;
create trigger inventory_feed_guard before insert or update or delete on public.pond_feed_entries for each row execute function public.guard_inventory_activity();
create trigger inventory_treatment_guard before insert or update or delete on public.pond_application_entries for each row execute function public.guard_inventory_activity();

create function public.save_inventory_feed_record(p_pond_id uuid,p_feed_date date,p_feed_product_id uuid,
 p_sessions numeric[],p_total numeric,p_feeding_time time,p_notes text,p_inventory_product uuid)
returns void language plpgsql security definer set search_path='' as $$
declare p public.ponds; item public.inventory_products; u public.inventory_usage; crop uuid;
 amounts numeric[]; i integer; cost numeric; allocated numeric:=0; cumulative numeric:=0; row_cost numeric; v_today date;
begin
 if not public.can_write_pond(p_pond_id) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
 select * into p from public.ponds where id=p_pond_id for update;
 select (now() at time zone timezone)::date into v_today from public.farms where id=p.farm_id;
 if p.status<>'ACTIVE' or p.stocking_date is null or p.total_stocked_pl<=0 or p_feed_date is null or p_feed_date<p.stocking_date or p_feed_date>v_today then raise exception 'Choose a feeding date during the active cycle'; end if;
 if p_total is null or p_total<=0 or p_total>999999999 or p_total<>round(p_total,3)
   or array_length(p_sessions,1) is distinct from 4 or array_ndims(p_sessions) is distinct from 1 or array_lower(p_sessions,1) is distinct from 1
   or exists(select 1 from unnest(p_sessions) q where q is null or q<0 or q>999999999 or q<>round(q,3))
   or p_feeding_time is null or p_notes is null or length(p_notes)>200 then raise exception 'Check feed quantities, time and notes'; end if;
 amounts:=p_sessions||(p_total-(select sum(q) from unnest(p_sessions) q));
 if amounts[5]<0 then raise exception 'Total day feed cannot be less than Feed 1–4'; end if;
 if (select count(distinct feed_product_id) from public.pond_feed_entries where pond_id=p.id and feed_date=p_feed_date)>1
   or exists(select 1 from public.pond_feed_entries where pond_id=p.id and feed_date=p_feed_date and session_number>4 and not(session_number=5 and session_label='Daily balance')) then raise exception 'Use Daily records for this multi-product day'; end if;
 select * into u from public.inventory_usage where source_key='feed:'||p.id||':'||p_feed_date for update;
 -- Lock products in a stable order when switching products.
 perform 1 from public.inventory_products where id in (u.product_id,p_inventory_product) order by id for update;
 perform set_config('aqualedger.inventory_write','yes',true);
 if u.id is not null and u.product_id is distinct from p_inventory_product then
   perform public.resize_inventory_usage(u.id,0); delete from public.inventory_usage where id=u.id; u.id:=null;
 end if;
 if p_inventory_product is null then
   -- Switching to an external product restores farm stock, then records external feed.
   if u.id is null and exists(select 1 from public.pond_feed_entries where pond_id=p.id and feed_date=p_feed_date and inventory_product_id is not null) then
     delete from public.pond_feed_entries where pond_id=p.id and feed_date=p_feed_date;
   end if;
   perform public.save_daily_feed_record(p.id,p_feed_date,p_feed_product_id,p_sessions,p_total,p_feeding_time,false,p_notes);
 else
   select * into item from public.inventory_products where id=p_inventory_product and farm_id=p.farm_id and category='Feed';
   if item.id is null then raise exception 'Choose feed from this farm inventory'; end if;
   select id into crop from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
   if crop is null then raise exception 'Start a cycle before using inventory'; end if;
   if u.id is null then
     insert into public.inventory_usage(product_id,pond_id,crop_id,activity_date,source,source_key,entered_by)
     values(item.id,p.id,crop,p_feed_date,'Feed','feed:'||p.id||':'||p_feed_date,auth.uid()) returning * into u;
   end if;
   cost:=public.resize_inventory_usage(u.id,p_total);
   -- Allocate cents across sessions with the final session carrying the remainder.
   for i in 1..5 loop
     if amounts[i]>0 then
       cumulative:=cumulative+amounts[i];
       row_cost:=round(cost*cumulative/p_total,2)-allocated;
       allocated:=allocated+row_cost;
       insert into public.pond_feed_entries(pond_id,feed_date,session_number,session_label,feed_product_id,quantity_kg,
         unit_price_snapshot,cost_snapshot,inventory_product_id,entered_by)
       values(p.id,p_feed_date,i,case when i=5 then 'Daily balance' else 'Feed '||i end,item.feed_product_id,amounts[i],round(cost/p_total,2),row_cost,item.id,auth.uid())
       on conflict(pond_id,feed_date,session_number) do update set session_label=excluded.session_label,feed_product_id=excluded.feed_product_id,
         quantity_kg=excluded.quantity_kg,unit_price_snapshot=excluded.unit_price_snapshot,cost_snapshot=excluded.cost_snapshot,
         inventory_product_id=excluded.inventory_product_id,entered_by=auth.uid(),updated_at=now();
     else delete from public.pond_feed_entries where pond_id=p.id and feed_date=p_feed_date and session_number=i; end if;
   end loop;
   insert into public.pond_feed_day_details(pond_id,feed_date,feeding_time,fasting,notes,entered_by)
     values(p.id,p_feed_date,p_feeding_time,false,btrim(p_notes),auth.uid())
     on conflict(pond_id,feed_date) do update set feeding_time=excluded.feeding_time,fasting=false,notes=excluded.notes,entered_by=auth.uid();
 end if;
 perform set_config('aqualedger.inventory_write','',true);
end $$;

create function public.save_inventory_treatment(p_request uuid,p_pond uuid,p_date date,p_product uuid,p_quantity numeric)
returns void language plpgsql security definer set search_path='' as $$
declare p public.ponds; item public.inventory_products; u public.inventory_usage; crop uuid; cost numeric; v_today date;
begin
 if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
 select * into p from public.ponds where id=p_pond for update;
 select (now() at time zone timezone)::date into v_today from public.farms where id=p.farm_id;
 if p.status<>'ACTIVE' or p.total_stocked_pl<=0 or p.stocking_date is null or p_date is null or p_date<p.stocking_date or p_date>v_today
   or p_request is null or p_quantity is null or p_quantity<=0 or p_quantity>999999999 or p_quantity<>round(p_quantity,3) then raise exception 'Choose a treatment date and positive quantity during this cycle'; end if;
 select * into item from public.inventory_products where id=p_product and farm_id=p.farm_id and category<>'Feed' for update;
 if item.id is null then raise exception 'Choose treatment stock from this farm'; end if;
 select * into u from public.inventory_usage where source_key='treatment:'||p_request;
 if found then
   if u.pond_id<>p.id or u.product_id<>item.id or u.quantity<>p_quantity or u.activity_date<>p_date then raise exception 'Treatment request already used'; end if;
   return;
 end if;
 select id into crop from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
 if crop is null then raise exception 'Start a cycle before using inventory'; end if;
 insert into public.inventory_usage(product_id,pond_id,crop_id,activity_date,source,source_key,entered_by)
 values(item.id,p.id,crop,p_date,'Treatment','treatment:'||p_request,auth.uid()) returning * into u;
 cost:=public.resize_inventory_usage(u.id,p_quantity);
 perform set_config('aqualedger.inventory_write','yes',true);
 insert into public.pond_application_entries(id,pond_id,application_date,treatment_date,display_name_snapshot,quantity,unit,amount,product_type,inventory_product_id,entered_by)
 values(p_request,p.id,now(),p_date,item.name,p_quantity,item.unit,cost,
   case when item.unit='kg' then 'POWDER' when item.unit='L' then 'LIQUID' end,item.id,auth.uid());
 perform set_config('aqualedger.inventory_write','',true);
end $$;

-- Product selection exposes quantities to pond workers, without exposing purchase prices.
create function public.get_inventory_stock(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.category,s.name) from (
 select p.*,coalesce(sum(r.quantity),0) total,coalesce(sum(r.remaining),0) remaining
 from public.inventory_products p left join public.inventory_receipts r on r.product_id=p.id
 where p.farm_id=p_farm group by p.id) s),'[]'::jsonb);
end $$;

-- Include both inventory and externally recorded inputs in culture reporting.
create function public.get_inventory_pond_usage(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.stocking_date desc,s.pond_name) from (
 select c.id,c.pond_id,p.name pond_name,c.stocking_date,c.closed_at,
   coalesce((select sum(e.cost_snapshot) from public.pond_feed_entries e where e.pond_id=p.id and e.feed_date>=c.stocking_date
     and (c.closed_at is null or e.feed_date<=(c.closed_at at time zone f.timezone)::date)),0)
   +coalesce((select sum(e.amount) from public.pond_application_entries e where e.pond_id=p.id
     and coalesce(e.treatment_date,(e.application_date at time zone f.timezone)::date)>=c.stocking_date
     and (c.closed_at is null or coalesce(e.treatment_date,(e.application_date at time zone f.timezone)::date)<=(c.closed_at at time zone f.timezone)::date)),0) total_cost
 from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id join public.farms f on f.id=p.farm_id
 where p.farm_id=p_farm and public.can_view_pond_financials(p.id)) s),'[]'::jsonb);
end $$;
create function public.get_inventory_crop_usage(p_crop uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.pond_crop_cycles; tz text;
begin
 select * into c from public.pond_crop_cycles where id=p_crop;
 if c.id is null or not public.can_view_pond_financials(c.pond_id) then raise exception 'Financial access not granted' using errcode='42501'; end if;
 select f.timezone into tz from public.ponds p join public.farms f on f.id=p.farm_id where p.id=c.pond_id;
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.activity_date desc,s.name) from (
 select e.feed_date activity_date, coalesce(ip.name,fp.brand||' '||fp.product_name) name,'Feed' source,'kg' unit,
   sum(e.quantity_kg) quantity,sum(e.cost_snapshot) cost,ip.package_weight,ip.package_unit,
   e.inventory_product_id is not null from_inventory
 from public.pond_feed_entries e join public.feed_products fp on fp.id=e.feed_product_id
 left join public.inventory_products ip on ip.id=e.inventory_product_id
 where e.pond_id=c.pond_id and e.feed_date>=c.stocking_date and (c.closed_at is null or e.feed_date<=(c.closed_at at time zone tz)::date)
 group by e.feed_date,ip.name,fp.brand,fp.product_name,ip.package_weight,ip.package_unit,e.inventory_product_id
 union all
 select coalesce(e.treatment_date,(e.application_date at time zone tz)::date),e.display_name_snapshot,'Treatment',e.unit,e.quantity,e.amount,
   ip.package_weight,ip.package_unit,e.inventory_product_id is not null
 from public.pond_application_entries e left join public.inventory_products ip on ip.id=e.inventory_product_id
 where e.pond_id=c.pond_id and coalesce(e.treatment_date,(e.application_date at time zone tz)::date)>=c.stocking_date
   and (c.closed_at is null or coalesce(e.treatment_date,(e.application_date at time zone tz)::date)<=(c.closed_at at time zone tz)::date)
 ) s),'[]'::jsonb);
end $$;
revoke all on function public.owns_inventory_farm(uuid),public.add_inventory_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric),
 public.save_inventory_feed_record(uuid,date,uuid,numeric[],numeric,time,text,uuid),public.save_inventory_treatment(uuid,uuid,date,uuid,numeric),
 public.get_inventory_stock(uuid),public.get_inventory_pond_usage(uuid),public.get_inventory_crop_usage(uuid) from public,anon;
grant execute on function public.owns_inventory_farm(uuid),public.add_inventory_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric),
 public.save_inventory_feed_record(uuid,date,uuid,numeric[],numeric,time,text,uuid),public.save_inventory_treatment(uuid,uuid,date,uuid,numeric),
 public.get_inventory_stock(uuid),public.get_inventory_pond_usage(uuid),public.get_inventory_crop_usage(uuid) to authenticated;
notify pgrst,'reload schema';

commit;
