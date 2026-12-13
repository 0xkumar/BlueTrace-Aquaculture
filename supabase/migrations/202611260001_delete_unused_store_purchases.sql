-- Delete only entirely unused purchases. Preserve private audit tombstones,
-- original request identities, stock snapshots and concurrent-writer checks.
begin;

alter table public.inventory_receipts add column if not exists ever_used boolean not null default false;
alter table public.store_pl_records add column if not exists ever_used boolean not null default false;

create table if not exists public.store_purchase_deletions (
  kind text not null check(kind in ('purchase','pl_purchase')),
  entry_id uuid not null,
  request_id uuid not null unique,
  farm_id uuid not null references public.farms(id),
  entered_by uuid not null references public.profiles(id),
  payload jsonb not null,
  previous_value jsonb not null,
  created_at timestamptz not null default clock_timestamp(),
  primary key(kind,entry_id)
);
alter table public.store_purchase_deletions enable row level security;
revoke all on public.store_purchase_deletions from public,anon,authenticated;

create or replace function public.prevent_store_pl_record_change() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_op='DELETE' and tg_table_name in ('store_pl_records','store_pl_cost_movements')
    and coalesce(current_setting('aqualedger.store_purchase_delete',true),'')='yes' then return old; end if;
  if tg_op='UPDATE' and tg_table_name='store_pl_records' then
    if new.ever_used and (to_jsonb(new)-array['ever_used','total_pl'])=(to_jsonb(old)-array['ever_used','total_pl']) then return new; end if;
  end if;
  if tg_op='UPDATE' and tg_table_name in ('store_pl_records','store_pl_cost_movements','pond_cycle_edit_requests')
    and coalesce(current_setting('aqualedger.store_entry_reprice',true),'')='yes' then return new; end if;
  if tg_op='UPDATE' and tg_table_name in ('store_pl_records','store_pl_cost_movements')
    and coalesce(current_setting('aqualedger.store_entry_edit',true),'')='yes' then return new; end if;
  raise exception 'Edit PL through Store. Saved pond allocations cannot be changed or deleted' using errcode='42501';
end $$;
revoke all on function public.prevent_store_pl_record_change() from public,anon,authenticated;

-- Returning used stock must not make its original purchase deletable again.
update public.inventory_receipts r set ever_used=true where not ever_used and (
  remaining<quantity or exists(select 1 from public.inventory_allocations a where a.receipt_id=r.id)
  or exists(select 1 from public.inventory_removal_allocations a where a.receipt_id=r.id));
-- PL costs use a shared weighted-average pool. Every purchase already in that
-- pool contributes to later removals, even if its FIFO quantity remains whole.
update public.store_pl_records r set ever_used=true where not r.removing and not r.ever_used
  and exists(select 1 from public.store_pl_records s where s.farm_id=r.farm_id and s.removing
    and (s.created_at,s.id)>(r.created_at,r.id));

create or replace function public.remember_inventory_purchase_use() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  new.ever_used:=old.ever_used or new.ever_used or new.remaining<new.quantity;
  return new;
end $$;
revoke all on function public.remember_inventory_purchase_use() from public,anon,authenticated;
drop trigger if exists remember_inventory_purchase_use on public.inventory_receipts;
create trigger remember_inventory_purchase_use before update on public.inventory_receipts
  for each row execute function public.remember_inventory_purchase_use();

create or replace function public.remember_pl_purchase_use() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.removing then
    update public.store_pl_records set ever_used=true
      where farm_id=new.farm_id and not removing and not ever_used;
  end if;
  return new;
end $$;
revoke all on function public.remember_pl_purchase_use() from public,anon,authenticated;
drop trigger if exists remember_pl_purchase_use on public.store_pl_records;
create trigger remember_pl_purchase_use after insert on public.store_pl_records
  for each row execute function public.remember_pl_purchase_use();

create or replace function public.prevent_deleted_store_purchase_reuse() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if exists(select 1 from public.store_purchase_deletions d
    where d.entry_id=new.id and d.kind=case when tg_table_name='inventory_receipts' then 'purchase' else 'pl_purchase' end) then
    raise exception 'This purchase was deleted. Start a new purchase to add it again' using errcode='22023';
  end if;
  return new;
end $$;
revoke all on function public.prevent_deleted_store_purchase_reuse() from public,anon,authenticated;
drop trigger if exists prevent_deleted_store_purchase_reuse on public.inventory_receipts;
create trigger prevent_deleted_store_purchase_reuse before insert on public.inventory_receipts
  for each row execute function public.prevent_deleted_store_purchase_reuse();
drop trigger if exists prevent_deleted_store_purchase_reuse on public.store_pl_records;
create trigger prevent_deleted_store_purchase_reuse before insert on public.store_pl_records
  for each row execute function public.prevent_deleted_store_purchase_reuse();

create or replace function public.delete_store_purchase(
  p_request uuid,p_farm uuid,p_entry uuid,p_kind text,p_expected_revision bigint
) returns uuid language plpgsql security definer set search_path='' as $$
declare r public.inventory_receipts; item public.inventory_products; pl public.store_pl_records;
  movement public.store_pl_cost_movements; saved public.store_purchase_deletions;
  v_payload jsonb; v_owner boolean;
begin
  if not public.can_add_store_stock(p_farm) then
    raise exception 'Store write access not granted' using errcode='42501'; end if;
  if p_request is null or p_entry is null or p_kind is null or p_kind not in ('purchase','pl_purchase')
    or p_expected_revision is null or p_expected_revision<0 then
    raise exception 'Choose a saved purchase to delete' using errcode='22023'; end if;
  -- Use the same lock order as purchase editing, feed, treatment and PL writers.
  perform 1 from public.farms where id=p_farm for update;
  perform id from public.ponds where farm_id=p_farm order by id for update;
  v_owner:=public.owns_inventory_farm(p_farm);
  v_payload:=jsonb_build_array(p_kind,p_entry,p_expected_revision);
  select * into saved from public.store_purchase_deletions where request_id=p_request;
  if found then
    if saved.farm_id<>p_farm or saved.entered_by<>auth.uid() or saved.payload<>v_payload then
      raise exception 'This deletion request was already used with different details' using errcode='22023'; end if;
    return p_entry;
  end if;
  if p_kind='purchase' then
    perform id from public.inventory_products where farm_id=p_farm order by id for update;
    select p.* into item from public.inventory_products p join public.inventory_receipts s on s.product_id=p.id
      where s.id=p_entry and p.farm_id=p_farm;
    if not found then raise exception 'This purchase is no longer in your farm''s Store' using errcode='22023'; end if;
    select * into strict r from public.inventory_receipts where id=p_entry for update;
    if not v_owner and r.entered_by<>auth.uid() then
      raise exception 'You can delete only your own unused purchases' using errcode='42501'; end if;
    if r.revision<>p_expected_revision then
      raise exception 'This purchase changed. Reopen it and try again' using errcode='40001'; end if;
    if r.ever_used or r.remaining<>r.quantity
      or exists(select 1 from public.inventory_allocations a where a.receipt_id=r.id)
      or exists(select 1 from public.inventory_removal_allocations a where a.receipt_id=r.id) then
      raise exception 'This purchase has already supplied stock and cannot be deleted' using errcode='22023'; end if;
    insert into public.store_purchase_deletions(kind,entry_id,request_id,farm_id,entered_by,payload,previous_value)
      values(p_kind,r.id,p_request,p_farm,auth.uid(),v_payload,to_jsonb(r));
    perform public.shift_store_stock_snapshots(item.id,r.received_at,r.fifo_sequence,-r.quantity,true);
    delete from public.inventory_receipts where id=r.id;
  else
    select * into pl from public.store_pl_records where id=p_entry and farm_id=p_farm for update;
    if not found then raise exception 'This purchase is no longer in your farm''s Store' using errcode='22023'; end if;
    if not v_owner and pl.entered_by<>auth.uid() then
      raise exception 'You can delete only your own unused purchases' using errcode='42501'; end if;
    if pl.revision<>p_expected_revision then
      raise exception 'This purchase changed. Reopen it and try again' using errcode='40001'; end if;
    if pl.removing or pl.ever_used or pl.cycle_edit_request_id is not null
      or exists(select 1 from public.pond_seed_stockings where request_key=pl.id)
      or exists(select 1 from public.manual_expenses where store_pl_record_id=pl.id)
      or exists(select 1 from public.store_pl_records s where s.farm_id=p_farm and s.removing
        and (s.created_at,s.id)>(pl.created_at,pl.id)) then
      raise exception 'This PL purchase has already supplied stock and cannot be deleted' using errcode='22023'; end if;
    select * into strict movement from public.store_pl_cost_movements where store_pl_record_id=pl.id for update;
    insert into public.store_purchase_deletions(kind,entry_id,request_id,farm_id,entered_by,payload,previous_value)
      values(p_kind,pl.id,p_request,p_farm,auth.uid(),v_payload,
        jsonb_build_object('record',to_jsonb(pl),'movement',to_jsonb(movement)));
    perform set_config('aqualedger.store_purchase_delete','yes',true);
    delete from public.store_pl_cost_movements where store_pl_record_id=pl.id;
    delete from public.store_pl_records where id=pl.id;
    perform set_config('aqualedger.store_purchase_delete','',true);
  end if;
  return p_entry;
end $$;
revoke all on function public.delete_store_purchase(uuid,uuid,uuid,text,bigint) from public,anon,authenticated;
grant execute on function public.delete_store_purchase(uuid,uuid,uuid,text,bigint) to authenticated;

create or replace function public.get_store_edit_history(p_farm uuid,p_offset integer default 0,p_limit integer default 100)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_owner boolean; v_add boolean;
begin
  if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
  if p_offset is null or p_offset<0 or p_limit is null or p_limit not between 1 and 200 then
    raise exception 'Invalid history page' using errcode='22023'; end if;
  v_owner:=public.owns_inventory_farm(p_farm); v_add:=public.can_add_store_stock(p_farm);
  return coalesce((select jsonb_agg(h.row order by h.created_at desc,h.id desc) from (
    select q.* from (
      select r.id,r.received_at created_at,jsonb_build_object('id',r.id,'kind','purchase','product_id',p.id,
        'category',p.category,'name',p.name,'unit',p.unit,'brand',p.brand,'feed_code',p.feed_code,'feed_number',p.feed_number,
        'package_weight',p.package_weight,'package_unit',p.package_unit,'quantity',r.quantity,'remaining',r.remaining,
        'purchase_quantity',coalesce(r.edited_quantity,case when jsonb_typeof(r.request_payload->5)='number' then (r.request_payload->>5)::numeric end,r.quantity),
        'purchase_unit',coalesce(r.edited_unit,r.request_payload->>6,p.unit),
        'total_cost',case when v_owner then r.total_cost end,
        'unit_cost',case when v_owner then coalesce(r.frozen_unit_cost,r.total_cost/r.quantity) end,
        'record_date',coalesce(r.record_date,(r.received_at at time zone f.timezone)::date),'created_at',r.received_at,
        'can_delete',(v_owner or (v_add and r.entered_by=auth.uid())) and not r.ever_used and r.quantity=r.remaining
          and not exists(select 1 from public.inventory_allocations a where a.receipt_id=r.id)
          and not exists(select 1 from public.inventory_removal_allocations a where a.receipt_id=r.id),
        'revision',r.revision,'consumed_quantity',r.quantity-r.remaining,'unit_price_locked',false,
        'can_edit',v_owner or (v_add and r.entered_by=auth.uid()),'can_edit_price',v_owner,
        'can_edit_product',v_owner and r.quantity=r.remaining
          and not exists(select 1 from public.inventory_allocations a where a.receipt_id=r.id)
          and not exists(select 1 from public.inventory_removal_allocations a where a.receipt_id=r.id),
        'previous_quantity',r.previous_quantity,
        'quantity_after',r.quantity_after,'actor_name',coalesce(r.actor_name_snapshot,a.full_name,'Name not recorded')) row
      from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id
      join public.farms f on f.id=p.farm_id left join public.profiles a on a.id=r.entered_by where p.farm_id=p_farm
      union all
      select r.id,r.created_at,jsonb_build_object('id',r.id,'kind','removal','product_id',p.id,
        'category',p.category,'name',p.name,'unit',p.unit,'package_weight',p.package_weight,'package_unit',p.package_unit,
        'quantity',r.quantity,'purchase_quantity',coalesce(r.edited_quantity,case when jsonb_typeof(r.request_payload->2)='number' then (r.request_payload->>2)::numeric end,r.quantity),
        'purchase_unit',coalesce(r.edited_unit,r.request_payload->>3,p.unit),'total_cost',case when v_owner then r.cost end,
        'record_date',coalesce(r.record_date,(r.created_at at time zone f.timezone)::date),'created_at',r.created_at,
        'revision',r.revision,'unit_price_locked',false,'can_edit_price',false,'can_edit',v_owner,'actor_name',coalesce(a.full_name,'Name not recorded'))
      from public.inventory_removals r join public.inventory_products p on p.id=r.product_id
      join public.farms f on f.id=p.farm_id left join public.profiles a on a.id=r.entered_by where p.farm_id=p_farm
      union all
      select r.id,r.created_at,jsonb_build_object('id',r.id,'kind',case when r.removing then 'pl_removal' else 'pl_purchase' end,
        'category','PL Purchase','name','PL','unit','PL','quantity',r.total_pl,'purchase_quantity',r.total_pl,'purchase_unit','PL',
        'purchased_pl',r.purchased_pl,'bonus_pl',r.bonus_pl,'each_price',case when v_owner then r.each_pl_price_rupees end,
        'total_price',case when v_owner then r.total_pl_price end,'transportation_charges',case when v_owner then r.transportation_charges end,
        'total_cost',case when v_owner then r.total_pl_price+r.transportation_charges end,
        'landed_unit_cost',case when v_owner then coalesce(r.frozen_landed_unit_cost,(r.total_pl_price+r.transportation_charges)/r.total_pl) end,
        'record_date',r.record_date,'created_at',r.created_at,'revision',r.revision,
        'unit_price_locked',false,'can_edit_price',v_owner,
        'can_edit',(v_owner or (v_add and not r.removing and r.entered_by=auth.uid()))
          and r.cycle_edit_request_id is null
          and not exists(select 1 from public.pond_seed_stockings s where s.request_key=r.id)
          and not exists(select 1 from public.manual_expenses e where e.store_pl_record_id=r.id),
        'can_delete',(v_owner or (v_add and r.entered_by=auth.uid())) and not r.removing and not r.ever_used
          and r.cycle_edit_request_id is null
          and not exists(select 1 from public.pond_seed_stockings s where s.request_key=r.id)
          and not exists(select 1 from public.manual_expenses e where e.store_pl_record_id=r.id)
          and not exists(select 1 from public.store_pl_records s where s.farm_id=p_farm and s.removing
            and (s.created_at,s.id)>(r.created_at,r.id)),
        'crop_linked',r.cycle_edit_request_id is not null
          or exists(select 1 from public.pond_seed_stockings s where s.request_key=r.id)
          or exists(select 1 from public.manual_expenses e where e.store_pl_record_id=r.id),
        'actor_name',coalesce(a.full_name,'Name not recorded'))
      from public.store_pl_records r left join public.profiles a on a.id=r.entered_by where r.farm_id=p_farm
    ) q order by q.created_at desc,q.id desc limit p_limit offset p_offset
  ) h),'[]'::jsonb);
end $$;
revoke all on function public.get_store_edit_history(uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.get_store_edit_history(uuid,integer,integer) to authenticated;

notify pgrst,'reload schema';
commit;
