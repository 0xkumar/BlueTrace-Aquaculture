-- Pack variants, purchase-specific availability and dependency-aware corrections.
-- Existing IDs remain valid; no farm data is removed by this migration.
begin;

drop trigger if exists store_product_definition_guard on public.inventory_products;
drop index if exists public.store_product_farm_name_unique;
drop index if exists public.inventory_product_identity;
create unique index inventory_product_identity on public.inventory_products
 (farm_id,category,public.store_product_name_key(name),unit,coalesce(package_weight,0),
  public.store_product_name_key(coalesce(package_unit,'')));
alter table public.inventory_products add column if not exists retired_at timestamptz;
alter table public.inventory_receipts add column if not exists usage_blocked_at timestamptz;
alter table public.inventory_receipts add column if not exists usage_blocked_by uuid references public.profiles(id);

create table if not exists public.store_lifecycle_requests (
 id uuid primary key, farm_id uuid not null references public.farms(id),
 entered_by uuid not null references public.profiles(id), payload jsonb not null,
 previous_value jsonb, created_at timestamptz not null default clock_timestamp()
);
alter table public.store_lifecycle_requests enable row level security;
revoke all on public.store_lifecycle_requests from public,anon,authenticated;

create or replace function public.store_cycle_is_protected(p_crop uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.pond_crop_cycles c where c.id=p_crop and
  (c.closed_at is not null or exists(select 1 from public.pond_nursery_transfers t
   where t.source_crop_id=c.id or t.destination_crop_id=c.id)))
$$;
create or replace function public.store_receipt_is_protected(p_receipt uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.inventory_allocations a
  join public.inventory_usage u on u.id=a.usage_id
  where a.receipt_id=p_receipt and public.store_cycle_is_protected(u.crop_id))
$$;
revoke all on function public.store_cycle_is_protected(uuid),public.store_receipt_is_protected(uuid) from public,anon,authenticated;
create or replace function public.store_pl_purchase_is_protected(p_receipt uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.store_pl_records original
  join public.store_pl_records movement on movement.farm_id=original.farm_id and movement.removing
   and (movement.created_at,movement.id)>=(original.created_at,original.id)
  left join public.pond_seed_stockings stocking on stocking.request_key=movement.id
  left join public.manual_expenses expense on expense.store_pl_record_id=movement.id
  left join public.pond_cycle_edit_requests edit on edit.id=movement.cycle_edit_request_id
  where original.id=p_receipt and public.store_cycle_is_protected(coalesce(stocking.crop_id,expense.crop_id,edit.crop_id)))
$$;
revoke all on function public.store_pl_purchase_is_protected(uuid) from public,anon,authenticated;

create or replace function public.guard_store_lifecycle() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_crop uuid; v_product public.inventory_products; v_receipt public.inventory_receipts;
begin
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
    and public.store_receipt_is_protected(old.id) then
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
   select crop_id into v_crop from public.inventory_usage where id=old.usage_id;
   if public.store_cycle_is_protected(v_crop) then
    raise exception 'This usage belongs to a closed or nursery-transferred cycle. Use Reset farm data for testing.' using errcode='22023';
   end if;
  end if;
  if tg_op='INSERT' or (tg_op='UPDATE' and (new.receipt_id<>old.receipt_id or new.quantity>old.quantity)) then
   select * into v_receipt from public.inventory_receipts where id=new.receipt_id for update;
   if v_receipt.usage_blocked_at is not null then
    raise exception 'This purchase is blocked from use. Restore its availability or choose other stock.' using errcode='22023';
   end if;
  end if;
 elsif tg_table_name in ('pond_feed_entries','pond_application_entries') then
  select crop_id into v_crop from public.pond_cycle_record_links
   where source_table=tg_table_name and record_id=old.id::text;
  if public.store_cycle_is_protected(v_crop) and
   (tg_op='DELETE' or (to_jsonb(new)-array['updated_at','entered_by'])
     is distinct from (to_jsonb(old)-array['updated_at','entered_by'])) then
   raise exception 'This record belongs to a closed or nursery-transferred cycle and is protected. Use Reset farm data to clear testing records.' using errcode='22023';
  end if;
 end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;
create or replace function public.normalize_store_variant_insert() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 new.name:=public.normalize_store_product_name(new.name);
 if new.package_unit is not null then new.package_unit:=public.normalize_store_product_name(new.package_unit); end if;
 return new;
end $$;
revoke all on function public.normalize_store_variant_insert() from public,anon,authenticated;
drop trigger if exists normalize_store_variant on public.inventory_products;
create trigger normalize_store_variant before insert on public.inventory_products for each row execute function public.normalize_store_variant_insert();
revoke all on function public.guard_store_lifecycle() from public,anon,authenticated;
drop trigger if exists store_lifecycle_definition on public.inventory_products;
create trigger store_lifecycle_definition before update on public.inventory_products for each row execute function public.guard_store_lifecycle();
drop trigger if exists store_lifecycle_receipt on public.inventory_receipts;
create trigger store_lifecycle_receipt before insert or update on public.inventory_receipts for each row execute function public.guard_store_lifecycle();
drop trigger if exists store_lifecycle_allocation on public.inventory_allocations;
create trigger store_lifecycle_allocation before insert or update or delete on public.inventory_allocations for each row execute function public.guard_store_lifecycle();
drop trigger if exists store_lifecycle_removal_allocation on public.inventory_removal_allocations;
create trigger store_lifecycle_removal_allocation before insert or update on public.inventory_removal_allocations for each row execute function public.guard_store_lifecycle();
drop trigger if exists store_lifecycle_pl on public.store_pl_records;
create trigger store_lifecycle_pl before update on public.store_pl_records for each row execute function public.guard_store_lifecycle();
drop trigger if exists store_lifecycle_feed on public.pond_feed_entries;
create trigger store_lifecycle_feed before update or delete on public.pond_feed_entries for each row execute function public.guard_store_lifecycle();
drop trigger if exists store_lifecycle_treatment on public.pond_application_entries;
create trigger store_lifecycle_treatment before update or delete on public.pond_application_entries for each row execute function public.guard_store_lifecycle();

-- Every writer takes product locks before receipt locks. Blocking a receipt
-- therefore cannot race FIFO consumption, and reductions can always return stock.
create or replace function public.resize_inventory_usage(p_usage uuid,p_quantity numeric) returns numeric
language plpgsql security definer set search_path='' as $$
declare u public.inventory_usage; a record; r record; delta numeric; take numeric; v_cost numeric;
begin
 select * into strict u from public.inventory_usage where id=p_usage for update;
 perform 1 from public.inventory_products where id=u.product_id for update;
 delta:=p_quantity-u.quantity;
 if delta<>0 and public.store_cycle_is_protected(u.crop_id) then
  raise exception 'This usage belongs to a closed or nursery-transferred cycle and is protected.' using errcode='22023';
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

-- Upgrade the existing removal writers without changing their validated RPC
-- signatures, rounding, retry identities or dated stock snapshots.
do $$ declare signature text; body text; begin
 foreach signature in array array[
  'public.add_store_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric,text,date)',
  'public.add_inventory_purchase(uuid,uuid,text,text,text,integer,numeric,text,numeric,text,numeric)',
  'public.resolve_store_edit_product(uuid,jsonb,text)'] loop
  body:=pg_get_functiondef(signature::regprocedure);
  body:=replace(body,$q$coalesce(package_unit,'')=coalesce(v_package,'')$q$,
   $q$public.store_product_name_key(coalesce(package_unit,''))=public.store_product_name_key(coalesce(v_package,''))$q$);
  body:=replace(body,$q$lower(coalesce(package_unit,''))=lower(coalesce(v_package,''))$q$,
   $q$public.store_product_name_key(coalesce(package_unit,''))=public.store_product_name_key(coalesce(v_package,''))$q$);
  execute body;
 end loop;
 foreach signature in array array[
  'public.remove_inventory_stock(uuid,uuid,uuid,numeric,text)',
  'public.edit_inventory_removal(uuid,uuid,uuid,numeric,text,date,bigint)'] loop
  body:=pg_get_functiondef(signature::regprocedure);
  if position('remaining>0 and usage_blocked_at is null' in body)=0 then
   body:=replace(body,'where product_id=item.id and remaining>0',
    'where product_id=item.id and remaining>0 and usage_blocked_at is null');
  end if;
  body:=replace(body,'from public.inventory_receipts where product_id=item.id;',
   'from public.inventory_receipts where product_id=item.id and usage_blocked_at is null;');
  execute body;
 end loop;
 body:=pg_get_functiondef('public.delete_store_purchase(uuid,uuid,uuid,text,bigint)'::regprocedure);
 body:=replace(body,'if r.ever_used or r.remaining<>r.quantity', 'if r.remaining<>r.quantity');
 body:=replace(body,'if not public.can_add_store_stock(p_farm) then',
  'if not public.owns_inventory_farm(p_farm) then');
 execute body;
end $$;

-- Balance snapshots describe the chosen pack variant. Name matching is used
-- only for catalog search, never to merge independent warehouse balances.
do $$ declare signature text; body text; begin
 foreach signature in array array[
  'public.snapshot_store_addition()',
  'public.shift_store_stock_snapshots(uuid,timestamp with time zone,bigint,numeric,boolean)',
  'public.edit_inventory_purchase(uuid,uuid,uuid,numeric,text,numeric,date,bigint,jsonb)'] loop
  body:=pg_get_functiondef(signature::regprocedure);
  body:=replace(body,'lower(p.name)=lower(product.name)','p.id=product.id');
  body:=replace(body,'lower(p.name)=lower(v_product.name)','p.id=v_product.id');
  body:=replace(body,'lower(p.name)=lower(item.name)','p.id=item.id');
  execute body;
 end loop;
end $$;

create or replace function public.delete_store_removal(p_request uuid,p_farm uuid,p_removal uuid,p_expected_revision bigint)
returns void language plpgsql security definer set search_path='' as $$
declare r public.inventory_removals; a record; previous public.store_lifecycle_requests; payload jsonb;
begin
 if not public.owns_inventory_farm(p_farm) then raise exception 'Only the farm owner can reverse stock removals.' using errcode='42501'; end if;
 if p_request is null or p_expected_revision is null then raise exception 'Choose a saved stock removal.' using errcode='22023'; end if;
 perform 1 from public.farms where id=p_farm for update;
 perform p.id from public.inventory_products p join public.inventory_removals m on m.product_id=p.id
  where m.id=p_removal and p.farm_id=p_farm for update of p;
 payload:=jsonb_build_array('reverse_removal',p_removal,p_expected_revision);
 select * into previous from public.store_lifecycle_requests where id=p_request;
 if found then
  if previous.farm_id<>p_farm or previous.entered_by<>auth.uid() or previous.payload<>payload then raise exception 'This request was already used with different details.' using errcode='22023'; end if;
  return;
 end if;
 select m.* into r from public.inventory_removals m join public.inventory_products p on p.id=m.product_id
  where m.id=p_removal and p.farm_id=p_farm for update of m;
 if not found then raise exception 'This stock removal no longer exists. Refresh Store.' using errcode='22023'; end if;
 if r.revision<>p_expected_revision then raise exception 'This removal changed. Reopen it and try again.' using errcode='40001'; end if;
 insert into public.store_lifecycle_requests(id,farm_id,entered_by,payload,previous_value)
  values(p_request,p_farm,auth.uid(),payload,to_jsonb(r));
 for a in select * from public.inventory_removal_allocations where removal_id=r.id order by receipt_id for update loop
  update public.inventory_receipts set remaining=remaining+a.quantity where id=a.receipt_id;
 end loop;
 delete from public.inventory_removal_allocations where removal_id=r.id;
 delete from public.inventory_removals where id=r.id;
 perform public.shift_store_stock_snapshots(r.product_id,r.stock_snapshot_at,0,r.quantity,true);
end $$;
revoke all on function public.delete_store_removal(uuid,uuid,uuid,bigint) from public,anon,authenticated;
grant execute on function public.delete_store_removal(uuid,uuid,uuid,bigint) to authenticated;

create or replace function public.get_inventory_stock(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_prices boolean;
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
 v_prices:=public.owns_inventory_farm(p_farm);
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.category,s.name,s.package_weight,s.package_unit) from (
  select p.*, greatest(coalesce(t.quantity,0),coalesce(sum(r.remaining),0)) total,
   coalesce(sum(r.remaining),0) remaining,coalesce(sum(r.quantity),0) purchased_total,
   coalesce(sum(r.remaining) filter(where r.usage_blocked_at is null),0) available,
   coalesce(sum(r.remaining) filter(where r.usage_blocked_at is not null),0) blocked,
   case when v_prices then coalesce(sum(r.remaining*coalesce(r.frozen_unit_cost,r.total_cost/nullif(r.quantity,0))),0) end remaining_value
  from public.inventory_products p left join public.inventory_receipts r on r.product_id=p.id
  left join public.inventory_stock_totals t on t.product_id=p.id where p.farm_id=p_farm group by p.id,t.quantity
 ) s),'[]'::jsonb);
end $$;

create or replace function public.get_store_purchase_dependencies(p_farm uuid,p_receipt uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare r public.inventory_receipts; v_items jsonb; v_owner boolean;
begin
 if not public.owns_inventory_farm(p_farm) then raise exception 'Only the farm owner can review purchase dependencies.' using errcode='42501'; end if;
 select s.* into r from public.inventory_receipts s join public.inventory_products p on p.id=s.product_id
  where s.id=p_receipt and p.farm_id=p_farm;
 if not found then raise exception 'This purchase no longer exists. Refresh Store.' using errcode='22023'; end if;
 v_owner:=public.owns_inventory_farm(p_farm);
 select coalesce(jsonb_agg(to_jsonb(q) order by q.activity_date,q.id),'[]'::jsonb) into v_items from (
  select u.id,u.source as kind,u.pond_id,p.name pond_name,u.crop_id,u.activity_date,u.quantity total_quantity,
   sum(a.quantity) purchase_quantity,c.closed_at is not null closed,
   public.store_cycle_is_protected(u.crop_id) protected,u.source_key,0::bigint revision,
   (select jsonb_agg(e.id order by e.session_number) from public.pond_feed_entries e
    where u.source='Feed' and e.pond_id=u.pond_id and e.feed_date=u.activity_date and e.inventory_product_id=u.product_id) feed_entry_ids
  from public.inventory_allocations a join public.inventory_usage u on u.id=a.usage_id
  join public.ponds p on p.id=u.pond_id join public.pond_crop_cycles c on c.id=u.crop_id
  where a.receipt_id=r.id group by u.id,p.name,c.closed_at
  union all
  select m.id,'Removal',null,null,null,coalesce(m.record_date,m.created_at::date),m.quantity,
   sum(a.quantity),false,false,null,m.revision,null from public.inventory_removal_allocations a
   join public.inventory_removals m on m.id=a.removal_id where a.receipt_id=r.id group by m.id
 ) q;
 return jsonb_build_object('receipt_id',r.id,'revision',r.revision,'quantity',r.quantity,'remaining',r.remaining,
  'blocked',r.usage_blocked_at is not null,'protected',public.store_receipt_is_protected(r.id),'items',v_items,
  'can_delete',v_owner and r.quantity=r.remaining and jsonb_array_length(v_items)=0,
  'can_manage',v_owner);
end $$;
revoke all on function public.get_store_purchase_dependencies(uuid,uuid) from public,anon,authenticated;
grant execute on function public.get_store_purchase_dependencies(uuid,uuid) to authenticated;

create or replace function public.set_store_purchase_blocked(p_request uuid,p_farm uuid,p_receipt uuid,p_blocked boolean,p_expected_revision bigint)
returns void language plpgsql security definer set search_path='' as $$
declare r public.inventory_receipts; previous public.store_lifecycle_requests; payload jsonb;
begin
 if not public.owns_inventory_farm(p_farm) then raise exception 'Only the farm owner can block or restore stock.' using errcode='42501'; end if;
 if p_request is null or p_blocked is null or p_expected_revision is null then raise exception 'Choose a saved purchase.' using errcode='22023'; end if;
 perform 1 from public.farms where id=p_farm for update;
 perform p.id from public.inventory_products p join public.inventory_receipts x on x.product_id=p.id
  where x.id=p_receipt and p.farm_id=p_farm for update of p;
 payload:=jsonb_build_array('block',p_receipt,p_blocked,p_expected_revision);
 select * into previous from public.store_lifecycle_requests where id=p_request;
 if found then
  if previous.farm_id<>p_farm or previous.entered_by<>auth.uid() or previous.payload<>payload then raise exception 'This request was already used with different details.' using errcode='22023'; end if;
  return;
 end if;
 select x.* into r from public.inventory_receipts x join public.inventory_products p on p.id=x.product_id
  where x.id=p_receipt and p.farm_id=p_farm for update of x;
 if not found then raise exception 'This purchase no longer exists. Refresh Store.' using errcode='22023'; end if;
 if r.revision<>p_expected_revision then raise exception 'This purchase changed. Reopen it and try again.' using errcode='40001'; end if;
 insert into public.store_lifecycle_requests(id,farm_id,entered_by,payload,previous_value) values(p_request,p_farm,auth.uid(),payload,to_jsonb(r));
 update public.inventory_receipts set usage_blocked_at=case when p_blocked then clock_timestamp() end,
  usage_blocked_by=case when p_blocked then auth.uid() end,revision=revision+1 where id=r.id;
end $$;
revoke all on function public.set_store_purchase_blocked(uuid,uuid,uuid,boolean,bigint) from public,anon,authenticated;
grant execute on function public.set_store_purchase_blocked(uuid,uuid,uuid,boolean,bigint) to authenticated;

create or replace function public.set_store_variant_retired(p_farm uuid,p_product uuid,p_retired boolean)
returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.owns_inventory_farm(p_farm) then raise exception 'Only the farm owner can retire or restore pack options.' using errcode='42501'; end if;
 if p_retired is null then raise exception 'Choose retire or restore.' using errcode='22023'; end if;
 perform 1 from public.farms where id=p_farm for update;
 perform 1 from public.inventory_products where id=p_product and farm_id=p_farm for update;
 if not found then raise exception 'This pack option no longer exists.' using errcode='22023'; end if;
 update public.inventory_products set retired_at=case when p_retired then coalesce(retired_at,clock_timestamp()) end where id=p_product;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id)
  values(auth.uid(),case when p_retired then 'STORE_VARIANT_RETIRED' else 'STORE_VARIANT_RESTORED' end,'inventory_product',p_product);
end $$;
revoke all on function public.set_store_variant_retired(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function public.set_store_variant_retired(uuid,uuid,boolean) to authenticated;

-- Preserve the existing paginated history contract while adding lifecycle state.
do $$ begin
 if to_regprocedure('public.store_edit_history_before_lifecycle(uuid,integer,integer)') is null then
  alter function public.get_store_edit_history(uuid,integer,integer) rename to store_edit_history_before_lifecycle;
 end if;
end $$;
revoke all on function public.store_edit_history_before_lifecycle(uuid,integer,integer) from public,anon,authenticated;
create or replace function public.get_store_edit_history(p_farm uuid,p_offset integer default 0,p_limit integer default 100)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare row jsonb; result jsonb:='[]'; r public.inventory_receipts; v_owner boolean; v_protected boolean;
begin
 v_owner:=public.owns_inventory_farm(p_farm);
 for row in select value from jsonb_array_elements(public.store_edit_history_before_lifecycle(p_farm,p_offset,p_limit)) loop
  if row->>'kind'='purchase' then
   select * into r from public.inventory_receipts where id=(row->>'id')::uuid;
   v_protected:=public.store_receipt_is_protected(r.id);
   row:=row||jsonb_build_object('usage_blocked',r.usage_blocked_at is not null,'protected',v_protected,
    'can_manage',v_owner,'can_delete',v_owner and r.quantity=r.remaining
     and not exists(select 1 from public.inventory_allocations where receipt_id=r.id)
     and not exists(select 1 from public.inventory_removal_allocations where receipt_id=r.id),
    'can_edit',coalesce((row->>'can_edit')::boolean,false) and not v_protected,
    'can_edit_price',v_owner and not v_protected,
    'can_edit_product',v_owner and not v_protected and r.quantity=r.remaining
     and not exists(select 1 from public.inventory_allocations where receipt_id=r.id)
     and not exists(select 1 from public.inventory_removal_allocations where receipt_id=r.id));
  elsif row->>'kind'='pl_purchase' then
   row:=row||jsonb_build_object('can_delete',v_owner and coalesce((row->>'can_delete')::boolean,false),
    'can_manage',v_owner,'protected',public.store_pl_purchase_is_protected((row->>'id')::uuid),
    'can_edit',coalesce((row->>'can_edit')::boolean,false) and not public.store_pl_purchase_is_protected((row->>'id')::uuid),
    'can_edit_price',v_owner and not public.store_pl_purchase_is_protected((row->>'id')::uuid));
  end if;
  result:=result||jsonb_build_array(row);
 end loop;
 return result;
end $$;
revoke all on function public.get_store_edit_history(uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.get_store_edit_history(uuid,integer,integer) to authenticated;
-- Pack variants share a company/code. Compact editing must neither merge
-- variants nor duplicate a usage key previously upgraded by Daily records.
do $$ declare body text; begin
 body:=pg_get_functiondef('public.save_inventory_feed_record(uuid,date,uuid,numeric[],numeric,time,text,uuid)'::regprocedure);
 body:=replace(body,'count(distinct feed_product_id)', 'count(distinct coalesce(inventory_product_id,feed_product_id))');
 body:=replace(body,
  $q$where source_key='feed:'||p.id||':'||p_feed_date for update$q$,
  $q$where pond_id=p.id and source='Feed' and activity_date=p_feed_date for update$q$);
 if position('v_inline_setting text' in body)=0 then
  body:=replace(body,'amounts numeric[];', 'v_inline_setting text; amounts numeric[];');
  body:=replace(body,$q$perform set_config('aqualedger.inventory_write','yes',true);$q$,
   $q$v_inline_setting:=coalesce(current_setting('aqualedger.inline_record_write',true),'');
 perform set_config('aqualedger.inline_record_write','yes',true);
 perform set_config('aqualedger.inventory_write','yes',true);$q$);
  body:=replace(body,$q$perform set_config('aqualedger.inventory_write','',true);$q$,
   $q$perform set_config('aqualedger.inline_record_write',v_inline_setting,true);
 perform set_config('aqualedger.inventory_write','',true);$q$);
 end if;
 execute body;
end $$;
notify pgrst,'reload schema';
commit;
