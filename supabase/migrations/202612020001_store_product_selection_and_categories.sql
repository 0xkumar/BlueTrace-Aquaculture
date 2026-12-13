-- Keep purchase/pond history while controlling which saved packs are offered.
begin;
alter table public.inventory_products add column if not exists ever_used boolean not null default false;
alter table public.inventory_products add column if not exists out_of_stock_since timestamptz;
alter table public.inventory_products add column if not exists selection_hidden boolean not null default false;

update public.inventory_products p set ever_used=true where not p.ever_used and (
 exists(select 1 from public.inventory_receipts r where r.product_id=p.id and (r.ever_used or r.remaining<r.quantity))
 or exists(select 1 from public.inventory_usage u where u.product_id=p.id and u.quantity>0)
 or exists(select 1 from public.inventory_removals m where m.product_id=p.id and m.quantity>0)
 or exists(select 1 from public.store_purchase_deletions d where d.kind='purchase'
   and d.previous_value->>'product_id'=p.id::text and coalesce((d.previous_value->>'ever_used')::boolean,false)));
-- The old schema did not record depletion times. Unknown dates begin now.
update public.inventory_products p set out_of_stock_since=clock_timestamp()
 where out_of_stock_since is null and not exists(
  select 1 from public.inventory_receipts r where r.product_id=p.id and r.remaining>0);

create or replace function public.forget_unused_store_product(p_id uuid) returns void
language plpgsql security definer set search_path='' as $$
declare deleted record;
begin
 if not exists(select 1 from public.inventory_products where id=p_id and not ever_used)
  or exists(select 1 from public.inventory_receipts where product_id=p_id)
  or exists(select 1 from public.inventory_usage where product_id=p_id)
  or exists(select 1 from public.inventory_removals where product_id=p_id)
  or exists(select 1 from public.pond_feed_entries where inventory_product_id=p_id)
  or exists(select 1 from public.pond_application_entries where inventory_product_id=p_id) then return; end if;
 -- Preserve the deletion audit's immutable name/category before forgetting the
 -- picker definition. Retry tombstones remain, so an old request cannot return.
 for deleted in select to_jsonb(d) value from public.store_purchase_deletions d
  where d.kind='purchase' and d.previous_value->>'product_id'=p_id::text loop
  perform public.capture_store_activity_details_row('store_purchase_deletions',deleted.value);
 end loop;
 delete from public.inventory_stock_totals where product_id=p_id;
 delete from public.inventory_products where id=p_id;
end $$;
revoke all on function public.forget_unused_store_product(uuid) from public,anon,authenticated;

create or replace function public.track_store_product_selection() returns trigger
language plpgsql security definer set search_path='' as $$
declare ids uuid[]; target uuid; balance numeric; used boolean;
begin
 if tg_op='INSERT' then ids:=array[new.product_id];
 elsif tg_op='DELETE' then ids:=array[old.product_id];
 else ids:=array[old.product_id,new.product_id]; end if;
 for target in select distinct unnest(ids) loop
  select coalesce(sum(remaining),0),coalesce(bool_or(ever_used or remaining<quantity),false)
   into balance,used from public.inventory_receipts where product_id=target;
  if tg_op<>'INSERT' and old.product_id=target then used:=used or old.ever_used; end if;
  update public.inventory_products set ever_used=ever_used or used,
   out_of_stock_since=case when balance>0 then null else coalesce(out_of_stock_since,clock_timestamp()) end,
   selection_hidden=case when balance>0 then false
    when tg_op='UPDATE' and old.product_id<>new.product_id and target=old.product_id
     and not exists(select 1 from public.inventory_receipts where product_id=target) then true
    else selection_hidden end where id=target;
 end loop;
 if tg_op='DELETE' then perform public.forget_unused_store_product(old.product_id); end if;
 return null;
end $$;
revoke all on function public.track_store_product_selection() from public,anon,authenticated;
drop trigger if exists track_store_product_selection on public.inventory_receipts;
create trigger track_store_product_selection after insert or update or delete on public.inventory_receipts
 for each row execute function public.track_store_product_selection();

create or replace function public.store_product_selectable(p_id uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce((select exists(select 1 from public.inventory_receipts r where r.product_id=p.id and r.remaining>0)
  or (not p.selection_hidden and (p.ever_used or exists(select 1 from public.inventory_receipts r where r.product_id=p.id))
   and (p.out_of_stock_since is null or now()<=p.out_of_stock_since+interval '6 months'))
 from public.inventory_products p where p.id=p_id),false)
$$;
revoke all on function public.store_product_selectable(uuid) from public,anon,authenticated;

create or replace function public.get_inventory_stock(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_prices boolean;
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
 v_prices:=public.owns_inventory_farm(p_farm);
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.category,s.name,s.package_weight,s.package_unit) from (
  select p.*,greatest(coalesce(t.quantity,0),coalesce(sum(r.remaining),0)) total,
   coalesce(sum(r.remaining),0) remaining,coalesce(sum(r.quantity),0) purchased_total,
   count(r.id)>0 has_purchases,
   coalesce(sum(r.remaining) filter(where r.usage_blocked_at is null),0) available,
   coalesce(sum(r.remaining) filter(where r.usage_blocked_at is not null),0) blocked,
   case when v_prices then coalesce(sum(r.remaining*coalesce(r.frozen_unit_cost,r.total_cost/nullif(r.quantity,0))),0) end remaining_value
  from public.inventory_products p left join public.inventory_receipts r on r.product_id=p.id
  left join public.inventory_stock_totals t on t.product_id=p.id where p.farm_id=p_farm group by p.id,t.quantity
 ) s),'[]'::jsonb);
end $$;

-- Warning-only duplicate detection shares the farm lock with insertion.
create or replace function public.add_store_purchase_with_notice(p_request uuid,p_farm uuid,p_category text,p_name text,
 p_brand text,p_feed_number integer,p_quantity numeric,p_unit text,p_package_weight numeric,
 p_package_unit text,p_price numeric,p_feed_code text,p_record_date date) returns jsonb
language plpgsql security definer set search_path='' as $$
declare product uuid; categories jsonb; identity text;
begin
 if not public.can_add_store_stock(p_farm) then raise exception 'Store write access not granted' using errcode='42501'; end if;
 perform 1 from public.farms where id=p_farm for update;
 product:=public.add_store_purchase(p_request,p_farm,p_category,p_name,p_brand,p_feed_number,
  p_quantity,p_unit,p_package_weight,p_package_unit,p_price,p_feed_code,p_record_date);
 select name into identity from public.inventory_products where id=product;
 select coalesce(jsonb_agg(category order by category),'[]'::jsonb) into categories from (
  select distinct p.category from public.inventory_products p where p.farm_id=p_farm and p.category<>p_category
   and public.store_product_name_key(p.name)=public.store_product_name_key(identity)
   and p.retired_at is null and public.store_product_selectable(p.id)
 ) q;
 return jsonb_build_object('product_id',product,'conflicting_categories',categories);
end $$;
revoke all on function public.add_store_purchase_with_notice(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric,text,date) from public,anon,authenticated;
grant execute on function public.add_store_purchase_with_notice(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric,text,date) to authenticated;

create or replace function public.resolve_store_category_product(p_farm uuid,p_product uuid,p_category text)
returns uuid language plpgsql security definer set search_path='' as $$
declare item public.inventory_products; target public.inventory_products;
begin
 select * into strict item from public.inventory_products where id=p_product and farm_id=p_farm;
 if item.category not in ('Probiotics','Minerals','Chemicals','Supplements','Other') or p_category is null
  or p_category not in ('Probiotics','Minerals','Chemicals','Supplements','Other') then
  raise exception 'Choose Probiotics, Minerals, Chemicals, Supplements or Other for this purchase.' using errcode='22023'; end if;
 select * into target from public.inventory_products where farm_id=p_farm and category=p_category
  and public.store_product_name_key(name)=public.store_product_name_key(item.name)
  and unit=item.unit and coalesce(package_weight,0)=coalesce(item.package_weight,0)
  and public.store_product_name_key(coalesce(package_unit,''))=public.store_product_name_key(coalesce(item.package_unit,'')) for update;
 if found then
  if target.retired_at is not null then raise exception 'The destination pack option is retired. Restore it before moving this purchase.' using errcode='22023'; end if;
  return target.id;
 end if;
 insert into public.inventory_products(farm_id,category,name,unit,package_weight,package_unit)
  values(p_farm,p_category,item.name,item.unit,item.package_weight,item.package_unit) returning id into target.id;
 return target.id;
end $$;
revoke all on function public.resolve_store_category_product(uuid,uuid,text) from public,anon,authenticated;

-- A classification-only correction can leave historical allocations untouched,
-- including closed cycles. Other protected receipt fields remain fixed.
create or replace function public.store_category_only_change(before_row jsonb,after_row jsonb) returns boolean
language sql stable security definer set search_path='' as $$
 select (before_row->'quantity',before_row->'remaining',before_row->'total_cost',before_row->'record_date')
   is not distinct from (after_row->'quantity',after_row->'remaining',after_row->'total_cost',after_row->'record_date')
  and exists(select 1 from public.inventory_products a join public.inventory_products b
   on a.farm_id=b.farm_id and public.store_product_name_key(a.name)=public.store_product_name_key(b.name) and a.unit=b.unit
    and a.package_weight is not distinct from b.package_weight
    and public.store_product_name_key(coalesce(a.package_unit,''))=public.store_product_name_key(coalesce(b.package_unit,''))
   where a.id=(before_row->>'product_id')::uuid and b.id=(after_row->>'product_id')::uuid
    and a.category in ('Probiotics','Minerals','Chemicals','Supplements','Other')
    and b.category in ('Probiotics','Minerals','Chemicals','Supplements','Other') and a.category<>b.category)
$$;
revoke all on function public.store_category_only_change(jsonb,jsonb) from public,anon,authenticated;

do $$ declare body text; begin
 body:=pg_get_functiondef('public.guard_store_lifecycle()'::regprocedure);
 if position('store_category_only_change' in body)=0 then
  body:=replace(body,'and public.store_receipt_is_protected(old.id) then',
   'and public.store_receipt_is_protected(old.id) and not public.store_category_only_change(to_jsonb(old),to_jsonb(new)) then');
  if position('store_category_only_change' in body)=0 then raise exception 'Store receipt guard could not be upgraded'; end if;
  execute body;
 end if;
 body:=pg_get_functiondef('public.edit_inventory_purchase(uuid,uuid,uuid,numeric,text,numeric,date,bigint,jsonb)'::regprocedure);
 if position('v_category_only boolean' in body)=0 then
  body:=replace(body,'v_previous numeric;', 'v_previous numeric; v_category_only boolean:=false;');
  body:=replace(body,'if p_product is not null then'||chr(10)||'    if r.quantity<>r.remaining',
   $q$if p_product is not null then
    if p_product->>'category' is distinct from item.category and
      (item.category not in ('Probiotics','Minerals','Chemicals','Supplements','Other') or
       coalesce(p_product->>'category','') not in ('Probiotics','Minerals','Chemicals','Supplements','Other')) then
      raise exception 'Category changes are limited to Probiotics, Minerals, Chemicals, Supplements and Other.' using errcode='22023';
    end if;
    if p_product->>'category_only'='true' then
      v_category_only:=true;
      v_product:=public.resolve_store_category_product(p_farm,item.id,p_product->>'category');
      select * into strict item from public.inventory_products where id=v_product;
    else
    if r.quantity<>r.remaining$q$);
  body:=replace(body,'select * into strict item from public.inventory_products where id=v_product;'||chr(10)||'  end if;',
   'select * into strict item from public.inventory_products where id=v_product;'||chr(10)||'    end if;'||chr(10)||'  end if;');
  body:=replace(body,'if previous_item.id<>item.id then',
   'if v_category_only then v_previous:=null;'||chr(10)||'  elsif previous_item.id<>item.id then');
  body:=replace(body,'edited_unit=p_unit,record_date=p_record_date,revision=revision+1',
   $q$edited_unit=p_unit,record_date=case when v_category_only and
    p_record_date=coalesce(r.record_date,(r.received_at at time zone (select timezone from public.farms where id=p_farm))::date)
    then r.record_date else p_record_date end,revision=revision+1$q$);
  body:=replace(body,$q$  perform public.shift_store_stock_snapshots(item.id,r.received_at,r.fifo_sequence,
    case when previous_item.id<>item.id then v_qty else v_qty-r.quantity end,true);$q$,
   $q$  if v_category_only then
    insert into public.inventory_stock_totals(product_id,quantity)
      select p.id,coalesce(sum(s.remaining),0) from public.inventory_products p
      left join public.inventory_receipts s on s.product_id=p.id where p.id in (previous_item.id,item.id)
      group by p.id on conflict(product_id) do update set quantity=excluded.quantity;
  else
    perform public.shift_store_stock_snapshots(item.id,r.received_at,r.fifo_sequence,
      case when previous_item.id<>item.id then v_qty else v_qty-r.quantity end,true);
  end if;$q$);
  if position('v_category_only:=true' in body)=0 or position('if v_category_only then'||chr(10)||'    insert' in body)=0 then
   raise exception 'Store category editing could not be upgraded'; end if;
  execute body;
 end if;
end $$;

-- Preserve existing permissions and price redaction, while exposing the
-- independent right to correct a treatment purchase's category.
do $$ declare body text; begin
 if to_regprocedure('public.get_store_edit_history_before_categories(uuid,integer,integer)') is null then
  body:=pg_get_functiondef('public.get_store_edit_history(uuid,integer,integer)'::regprocedure);
  body:=replace(body,'public.get_store_edit_history(', 'public.get_store_edit_history_before_categories(');
  execute body;
 end if;
end $$;
revoke all on function public.get_store_edit_history_before_categories(uuid,integer,integer) from public,anon,authenticated;
create or replace function public.get_store_edit_history(p_farm uuid,p_offset integer default 0,p_limit integer default 100)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare owner boolean; result jsonb;
begin
 result:=public.get_store_edit_history_before_categories(p_farm,p_offset,p_limit);
 owner:=public.owns_inventory_farm(p_farm);
 return coalesce((select jsonb_agg(value||jsonb_build_object('can_edit_category',can_category,
   'can_edit',coalesce((value->>'can_edit')::boolean,false) or can_category) order by ordinality)
  from (select value,ordinality,owner and value->>'kind'='purchase' and value->>'category'
   in ('Probiotics','Minerals','Chemicals','Supplements','Other') can_category
   from jsonb_array_elements(result) with ordinality) q),'[]'::jsonb);
end $$;
revoke all on function public.get_store_edit_history(uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.get_store_edit_history(uuid,integer,integer) to authenticated;
do $$ declare item record; begin
 for item in select p.id from public.inventory_products p where not p.ever_used
  and exists(select 1 from public.store_purchase_deletions d
   where d.kind='purchase' and d.previous_value->>'product_id'=p.id::text) loop
  perform public.forget_unused_store_product(item.id);
 end loop;
end $$;
commit;
