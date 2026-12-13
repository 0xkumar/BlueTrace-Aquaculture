-- Reset permanently deletes the selected farm's records and replaces its
-- identity with one empty shell. Old IDs cannot accept delayed device writes.
-- Login, subscription and independent farms are never deleted.
begin;
alter table public.farm_reset_requests drop constraint if exists farm_reset_requests_previous_farm_id_fkey;
alter table public.farm_reset_requests drop constraint if exists farm_reset_requests_new_farm_id_fkey;
-- Request tombstones intentionally outlive deleted farms for safe retries.
create table if not exists public.farm_reset_deletion_scope (
 transaction_id bigint not null, farm_id uuid not null, actor_id uuid not null,
 primary key(transaction_id,farm_id)
);
alter table public.farm_reset_deletion_scope enable row level security;
revoke all on public.farm_reset_deletion_scope from public,anon,authenticated;

create or replace function public.farm_reset_deleting(p_row jsonb) returns boolean
language plpgsql volatile security definer set search_path='' as $$
declare f uuid; p uuid; product uuid; pl uuid;
begin
 f:=nullif(p_row->>'farm_id','')::uuid;
 p:=coalesce(nullif(p_row->>'pond_id',''),nullif(p_row->>'source_pond_id',''))::uuid;
 product:=nullif(p_row->>'product_id','')::uuid;
 pl:=nullif(p_row->>'store_pl_record_id','')::uuid;
 if f is null and p is not null then select farm_id into f from public.ponds where id=p; end if;
 if f is null and product is null and p_row->>'receipt_id' is not null then
  select product_id into product from public.inventory_receipts where id=(p_row->>'receipt_id')::uuid;
 end if;
 if f is null and product is not null then select farm_id into f from public.inventory_products where id=product; end if;
 if f is null and pl is not null then select farm_id into f from public.store_pl_records where id=pl; end if;
 return exists(select 1 from public.farm_reset_deletion_scope
  where transaction_id=txid_current() and farm_id=f and actor_id=auth.uid());
end $$;
revoke all on function public.farm_reset_deleting(jsonb) from public,anon,authenticated;

create or replace function public.guard_store_lifecycle() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_crop uuid; v_product public.inventory_products; v_receipt public.inventory_receipts;
begin
 if tg_op='DELETE' and public.farm_reset_deleting(to_jsonb(old)) then return old; end if;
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
revoke all on function public.guard_store_lifecycle() from public,anon,authenticated;

create or replace function public.prevent_store_pl_record_change() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if tg_op='DELETE' and public.farm_reset_deleting(to_jsonb(old)) then return old; end if;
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

create or replace function public.protect_store_pl_expense() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_valid boolean;
begin
 if tg_op='DELETE' and public.farm_reset_deleting(to_jsonb(old)) then return old; end if;
  if tg_op='UPDATE' and old.store_pl_record_id is not null
    and coalesce(current_setting('aqualedger.store_entry_reprice',true),'')='yes'
    and (to_jsonb(new)-array['amount','updated_at'])=(to_jsonb(old)-array['amount','updated_at'])
    and new.amount=(select -cost_delta from public.store_pl_cost_movements where store_pl_record_id=old.store_pl_record_id) then
    return new;
  end if;
  if tg_op<>'INSERT' and (old.store_pl_record_id is not null or old.cycle_edit_request_id is not null) then
    raise exception 'Store PL cost follows its saved stocking allocation and cannot be changed or deleted' using errcode='42501';
  end if;
  if tg_op='DELETE' then return old; end if;
  if new.crop_id is not null and not exists(select 1 from public.pond_crop_cycles c where c.id=new.crop_id and c.pond_id=new.pond_id) then
    raise exception 'Expense crop does not belong to this pond' using errcode='22023';
  end if;
  if new.cycle_edit_request_id is not null then
    select exists(select 1 from public.pond_cycle_edit_requests e
      join public.store_pl_records r on r.cycle_edit_request_id=e.id
      join public.store_pl_cost_movements m on m.store_pl_record_id=r.id
      where e.id=new.cycle_edit_request_id and e.crop_id=new.crop_id and e.pond_id=new.pond_id
        and e.entered_by=new.entered_by and new.entered_by=auth.uid()
        and new.store_pl_record_id=r.id and new.category='PL purchase' and new.currency='INR'
        and new.expense_date=r.record_date and new.amount=-m.cost_delta
        and new.amount=e.cost_delta) into v_valid;
    if not v_valid then raise exception 'Expense does not match its cycle PL adjustment' using errcode='22023'; end if;
  elsif new.store_pl_record_id is not null then
    select exists(select 1 from public.store_pl_records r
      join public.store_pl_cost_movements m on m.store_pl_record_id=r.id
      join public.pond_seed_stockings s on s.request_key=r.id and s.crop_id=new.crop_id
      join public.pond_crop_cycles c on c.id=s.crop_id
      join public.ponds p on p.id=c.pond_id
      where r.id=new.store_pl_record_id and r.removing and c.from_store
        and r.farm_id=p.farm_id and c.id=r.id and p.id=new.pond_id
        and r.purchased_pl=s.purchased_pl and r.bonus_pl=s.bonus_pl
        and new.expense_date=s.stocking_date and new.entered_by=r.entered_by
        and new.category='PL purchase' and new.currency='INR' and new.amount=-m.cost_delta)
      into v_valid;
    if not v_valid then raise exception 'Expense does not match the saved Store PL allocation' using errcode='22023'; end if;
  end if;
  return new;
end $$;
revoke all on function public.protect_store_pl_expense() from public,anon,authenticated;

create or replace function public.guard_reset_workspace_write() returns trigger
language plpgsql volatile security definer set search_path='' as $$
declare row_data jsonb; farm uuid; pond uuid; product uuid;
begin
 row_data:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
 if public.farm_reset_deleting(row_data) then
  if tg_op='DELETE' then return old; else return new; end if;
 end if;
 farm:=(row_data->>'farm_id')::uuid;
 pond:=(row_data->>'pond_id')::uuid;
 product:=(row_data->>'product_id')::uuid;
 if farm is null and pond is not null then select farm_id into farm from public.ponds where id=pond; end if;
 if farm is null and product is not null then select farm_id into farm from public.inventory_products where id=product; end if;
 if exists(select 1 from public.farms where id=farm and archived_at is not null)
  or exists(select 1 from public.farm_reset_requests where previous_farm_id=farm) then
  raise exception 'This farm workspace was reset. Refresh and reopen the current farm.' using errcode='22023';
 end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;
revoke all on function public.guard_reset_workspace_write() from public,anon,authenticated;

-- Backfills cannot resurrect deleted farms or copy reset history into an empty farm.
create or replace function public.append_store_activity(
 p_key text,p_farm uuid,p_type text,p_at timestamptz,p_actor uuid,p_name text default null
) returns void language sql security definer set search_path='' as $$
 insert into public.store_activity_events(event_key,farm_id,activity_type,occurred_at,actor_name)
 select p_key,p_farm,p_type,p_at,coalesce(nullif(btrim(p_name),''),
  (select nullif(btrim(full_name),'') from public.profiles where id=p_actor),'Name not recorded')
 where p_farm is not null and p_at is not null and p_type<>'farm_reset'
  and exists(select 1 from public.farms where id=p_farm and archived_at is null)
 on conflict(event_key) do nothing
$$;
revoke all on function public.append_store_activity(text,uuid,text,timestamptz,uuid,text) from public,anon,authenticated;

create or replace function public.preview_farm_reset(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.owns_inventory_farm(p_farm) then raise exception 'Only the farm owner can reset farm data.' using errcode='42501'; end if;
 return jsonb_build_object('farm_id',p_farm,'name',(select name from public.farms where id=p_farm),
  'reset_mode','delete_all',
  'ponds',(select count(*) from public.ponds where farm_id=p_farm),
  'cycles',(select count(*) from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id where p.farm_id=p_farm),
  'products',(select count(*) from public.inventory_products where farm_id=p_farm),
  'purchases',(select count(*) from public.inventory_receipts r join public.inventory_products p on p.id=r.product_id where p.farm_id=p_farm),
  'pl_purchases',(select count(*) from public.store_pl_records where farm_id=p_farm and not removing),
  'team',(select count(*) from public.farm_members where farm_id=p_farm),
  'shared_transactions',(select count(*) from public.seed_agreements where farm_id=p_farm)+
   (select count(*) from public.buyer_deals d join public.ponds p on p.id=d.pond_id where p.farm_id=p_farm));
end $$;

create or replace function public.reset_farm_data(p_request uuid,p_farm uuid,p_confirmation text)
returns uuid language plpgsql security definer set search_path='' as $$
declare f public.farms; old_request public.farm_reset_requests; next_id uuid;
 new_farm uuid:=gen_random_uuid(); farm_ids uuid[]; pond_ids uuid[]; crop_ids uuid[]; product_ids uuid[];
 block_keys text[]; seed_ids uuid[]; entities uuid[]; deleted jsonb; target record;
 inventory_setting text:=coalesce(current_setting('aqualedger.inventory_write',true),'');
 inline_setting text:=coalesce(current_setting('aqualedger.inline_record_write',true),'');
begin
 if not public.has_app_data_access() then raise exception 'Active farm access required.' using errcode='42501'; end if;
 if p_request is null then raise exception 'Choose a reset request.' using errcode='22023'; end if;
 perform 1 from public.profiles where id=auth.uid() for update;
 select * into old_request from public.farm_reset_requests where id=p_request;
 if found then
  if old_request.previous_farm_id is distinct from p_farm or old_request.entered_by is distinct from auth.uid()
   or old_request.confirmation is distinct from p_confirmation then
   raise exception 'This reset request was already used with different details.' using errcode='22023';
  end if;
  next_id:=old_request.new_farm_id;
  -- A retry after another reset must return the current surviving workspace.
  loop
   select new_farm_id into new_farm from public.farm_reset_requests
    where previous_farm_id=next_id and entered_by=auth.uid() order by created_at desc limit 1;
   exit when not found;
   next_id:=new_farm;
  end loop;
  return next_id;
 end if;
 select * into f from public.farms where id=p_farm for update;
 if f.id is null or f.owner_user_id<>auth.uid() or f.archived_at is not null then
  raise exception 'Only the farm owner can reset an active farm. Refresh your farm list.' using errcode='42501';
 end if;
 if p_confirmation is distinct from f.name then raise exception 'Type the farm name exactly to confirm the reset.' using errcode='22023'; end if;
 -- Include only proven reset ancestors, never independent farms with the same name.
 with recursive lineage(id) as (
  select f.id union select r.previous_farm_id from public.farm_reset_requests r join lineage l on r.new_farm_id=l.id where r.entered_by=auth.uid()
 ) select coalesce(array_agg(a.id),'{}') into farm_ids from public.farms a join lineage l on l.id=a.id where a.owner_user_id=auth.uid();
 perform id from public.farms where id=any(farm_ids) order by id for update;
 perform id from public.ponds where farm_id=any(farm_ids) order by id for update;
 perform id from public.inventory_products where farm_id=any(farm_ids) order by id for update;
 select coalesce(array_agg(id),'{}') into pond_ids from public.ponds where farm_id=any(farm_ids);
 select coalesce(array_agg(id),'{}') into crop_ids from public.pond_crop_cycles where pond_id=any(pond_ids);
 select coalesce(array_agg(id),'{}') into product_ids from public.inventory_products where farm_id=any(farm_ids);
 select coalesce(array_agg(distinct user_id::text||':'||block_id::text),'{}') into block_keys from public.pond_block_members where pond_id=any(pond_ids);
 select coalesce(array_agg(s.id),'{}') into seed_ids from public.seed_agreements s where s.farm_id=any(farm_ids) or
  (s.farm_id is null and s.farmer_user_id=auth.uid() and
   (exists(select 1 from public.seed_pond_allocations a where a.seed_agreement_id=s.id and a.pond_id=any(pond_ids)) or
    exists(select 1 from public.pond_seed_stockings a where a.seed_agreement_id=s.id and a.pond_id=any(pond_ids))) and
   not exists(select 1 from public.seed_pond_allocations a where a.seed_agreement_id=s.id and not a.pond_id=any(pond_ids)) and
   not exists(select 1 from public.pond_seed_stockings a where a.seed_agreement_id=s.id and not a.pond_id=any(pond_ids)));
 entities:=farm_ids||pond_ids||crop_ids||product_ids;
 -- Reject invalid cross-farm references rather than deleting another farm's stock or setup.
 if exists(select 1 from public.inventory_usage where
   (pond_id=any(pond_ids)) is distinct from (product_id=any(product_ids)))
  or exists(select 1 from public.pond_nursery_transfers where
   (source_pond_id=any(pond_ids)) is distinct from (destination_pond_id=any(pond_ids)))
  or exists(select 1 from public.seed_pond_allocations a join public.seed_agreements s on s.id=a.seed_agreement_id
   where s.farm_id is not null and (a.pond_id=any(pond_ids)) is distinct from (s.farm_id=any(farm_ids))) then
  raise exception 'This farm has inconsistent links to another farm. Contact support before resetting.' using errcode='22023';
 end if;
 insert into public.farm_reset_deletion_scope select txid_current(),id,auth.uid() from unnest(farm_ids) id;
 perform set_config('aqualedger.inventory_write','yes',true);
 perform set_config('aqualedger.inline_record_write','yes',true);
 -- Ordered child-first deletion keeps all normal history/ledger protections enabled.
 for target in select * from (values
  ('pond_cycle_record_links','crop_id=any($3)'),
  ('pond_cycle_shares','crop_id=any($3)'),
  ('harvest_awards','opportunity_id in(select id from public.harvest_opportunities where pond_id=any($2))'),
  ('harvest_messages','invite_id in(select id from public.harvest_invites where opportunity_id in(select id from public.harvest_opportunities where pond_id=any($2)))'),
  ('harvest_invites','opportunity_id in(select id from public.harvest_opportunities where pond_id=any($2))'),
  ('harvest_opportunities','pond_id=any($2)'),
  ('harvest_finalizations','harvest_id in(select id from public.harvests where pond_id=any($2))'),
  ('harvest_submissions','harvest_id in(select id from public.harvests where pond_id=any($2))'),
  ('harvests','pond_id=any($2)'),
  ('buyer_deals','pond_id=any($2)'),
  ('seed_pond_allocations','pond_id=any($2)'),
  ('pond_seed_stockings','pond_id=any($2)'),
  ('pond_nursery_transfer_allocations','source_pond_id=any($2) or destination_pond_id=any($2)'),
  ('pond_nursery_transfers','source_pond_id=any($2) or destination_pond_id=any($2)'),
  ('inventory_allocations','receipt_id in(select id from public.inventory_receipts where product_id=any($4))'),
  ('inventory_removal_allocations','receipt_id in(select id from public.inventory_receipts where product_id=any($4))'),
  ('inventory_usage','product_id=any($4)'),
  ('inventory_removals','product_id=any($4)'),
  ('inventory_receipts','product_id=any($4)'),
  ('inventory_stock_totals','product_id=any($4)'),
  ('pond_feed_entries','pond_id=any($2)'),
  ('pond_application_entries','pond_id=any($2)'),
  ('pond_feed_day_details','pond_id=any($2)'),
  ('manual_expenses','pond_id=any($2)'),
  ('count_samples','pond_id=any($2)'),
  ('pond_metric_snapshots','pond_id=any($2)'),
  ('pond_growth_observations','pond_id=any($2)'),
  ('pond_tray_checks','pond_id=any($2)'),
  ('pond_water_reports','pond_id=any($2)'),
  ('pond_vibrio_reports','pond_id=any($2)'),
  ('pond_harvest_records','pond_id=any($2)'),
  ('store_pl_removal_requests','store_pl_record_id in(select id from public.store_pl_records where farm_id=any($1))'),
  ('store_pl_cost_movements','farm_id=any($1)'),
  ('store_pl_records','farm_id=any($1)'),
  ('pond_cycle_edit_requests','pond_id=any($2)'),
  ('pond_cycle_counters','pond_id=any($2)'),
  ('pond_crop_cycles','pond_id=any($2)'),
  ('seed_agreements','id=any($5)'),
  ('inventory_products','farm_id=any($1)'),
  ('application_catalog_items','farm_id=any($1)'),
  ('store_entry_edit_requests','farm_id=any($1)'),
  ('store_lifecycle_requests','farm_id=any($1)'),
  ('store_purchase_deletions','farm_id=any($1)'),
  ('store_activity_events','farm_id=any($1)'),
  ('farmer_report_selections','farm_id=any($1)'),
  ('farm_invitations','farm_id=any($1)'),
  ('farm_member_pond_access','pond_id=any($2) or farm_member_id in(select id from public.farm_members where farm_id=any($1))'),
  ('farm_members','farm_id=any($1)'),
  ('pond_stars','pond_id=any($2)'),
  ('pond_block_members','pond_id=any($2)'),
  ('ponds','farm_id=any($1)')
 ) as targets(table_name,predicate) loop
  for deleted in execute format('delete from public.%I as removed where %s returning to_jsonb(removed)',target.table_name,target.predicate)
   using farm_ids,pond_ids,crop_ids,product_ids,seed_ids loop
   if deleted->>'id' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then entities:=array_append(entities,(deleted->>'id')::uuid); end if;
  end loop;
 end loop;
 delete from public.pond_blocks b where (b.user_id::text||':'||b.id::text)=any(block_keys) and not exists(select 1 from public.pond_block_members m where m.user_id=b.user_id and m.block_id=b.id);
 delete from public.reviews where source_transaction_id=any(entities) or subject_id=any(entities);
 delete from public.notifications where entity_id=any(entities);
 delete from public.audit_logs where entity_id=any(entities);
 -- The single retained shell carries only its name; setup uses new-farm defaults.
 insert into public.farms(id,owner_user_id,name) values(new_farm,f.owner_user_id,f.name);
 insert into public.farm_reset_requests(id,previous_farm_id,new_farm_id,entered_by,confirmation)
  values(p_request,f.id,new_farm,auth.uid(),p_confirmation);
 delete from public.store_activity_events where farm_id=new_farm;
 delete from public.farms where id=any(farm_ids);
 delete from public.farm_reset_deletion_scope where transaction_id=txid_current() and actor_id=auth.uid();
 perform set_config('aqualedger.inventory_write',inventory_setting,true);
 perform set_config('aqualedger.inline_record_write',inline_setting,true);
 return new_farm;
end $$;
revoke all on function public.preview_farm_reset(uuid),public.reset_farm_data(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.preview_farm_reset(uuid),public.reset_farm_data(uuid,uuid,text) to authenticated;
-- New clients use a distinct RPC so they can never invoke the old archive-only reset.
create or replace function public.reset_farm_data_completely(p_request uuid,p_farm uuid,p_confirmation text)
returns uuid language sql volatile security definer set search_path='' as $$
 select public.reset_farm_data(p_request,p_farm,p_confirmation)
$$;
revoke all on function public.reset_farm_data_completely(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.reset_farm_data_completely(uuid,uuid,text) to authenticated;
notify pgrst,'reload schema';
commit;
