-- Purpose: allow an owner-confirmed farm reset to remove Pond Activity safely.
-- Installing this update does not reset a farm or change existing records.
-- Keep the farm foreign key, normal activity, owner checks, and RPC contracts.
-- Apply after clean farm reset and Pond Activity; reapplication is supported.
begin;
set local lock_timeout='5s';

-- Refuse unrelated/older reset implementations instead of partially repairing.
do $preflight$
begin
 if to_regclass('public.pond_activity_events') is null
  or to_regclass('public.farm_reset_deletion_scope') is null
  or to_regprocedure('public.farm_reset_deleting(jsonb)') is null
  or to_regprocedure('public.reset_farm_data_cleanly(uuid,uuid,text)') is null
  or to_regprocedure('public.farm_reset_record_farm(jsonb)') is null then
  raise exception 'Install clean farm reset and Pond Activity before this repair.';
 end if;
 if md5((select prosrc from pg_proc where oid='public.reset_farm_data(uuid,uuid,text)'::regprocedure))
     not in ('37fa4059a8567da7e32a4ed6665648fe','883a777b81c176aa808ad504653469a0')
  or md5((select prosrc from pg_proc where oid='public.capture_pond_activity()'::regprocedure))
     not in ('0b0754c3e588178eb5e6f75df5ffffcb','08a20cf967894813af0728195fced9e8')
  or md5((select prosrc from pg_proc where oid='public.guard_reset_workspace_write()'::regprocedure))
     not in ('24227abdd6efcf0315fcb0b72d843d2b','3bf5cd20109e7770b6c08d4e0d2ba581') then
  raise exception 'Reset or activity functions differ from the verified version. No changes were made.';
 end if;
end $preflight$;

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
 -- Root creation must not appear after reset has collected its pond/product
 -- IDs. SHARE blocks behind reset's NO KEY UPDATE; child writers keep their
 -- existing pond/product locks and never acquire a conflicting farm lock.
 if tg_table_name in ('ponds','inventory_products') and tg_op<>'DELETE' then
  if tg_op='INSERT' or (to_jsonb(old)->>'farm_id') is distinct from (row_data->>'farm_id') then
   perform 1 from public.farms where id=farm for share;
   if not found then
    raise exception 'This farm workspace was reset. Refresh and reopen the current farm.' using errcode='22023';
   end if;
  end if;
 end if;
 if exists(select 1 from public.farms where id=farm and archived_at is not null)
  or exists(select 1 from public.farm_reset_requests where previous_farm_id=farm) then
  raise exception 'This farm workspace was reset. Refresh and reopen the current farm.' using errcode='22023';
 end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;

create or replace function public.capture_pond_activity() returns trigger
language plpgsql security definer set search_path='' as $$
declare b jsonb; a jsonb; r jsonb; p public.ponds; src text; key text; actor text;
 old_event public.pond_activity_events; related uuid; related_name text; kind text;
begin
 -- Only the private, transaction- and actor-bound reset scope suppresses logs.
 -- Normal deletions keep their snapshots; request flags cannot bypass logging.
 if tg_op='DELETE' and public.farm_reset_deleting(to_jsonb(old)) then return null; end if;
 if tg_op<>'INSERT' then b:=public.pond_activity_value(tg_table_name,to_jsonb(old)); end if;
 if tg_op<>'DELETE' then a:=public.pond_activity_value(tg_table_name,to_jsonb(new)); end if;
 r:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
 if coalesce(a,b) is null then return null; end if;
 -- A nursery transfer's stocking is its automatic counterpart, not another usage.
 if tg_table_name='pond_seed_stockings' and r->>'source_kind'='TRANSFER' then return null; end if;
 -- Empty default day metadata is created automatically when feed is saved.
 if tg_table_name='pond_feed_day_details' and
  not coalesce((a->>'fasting')::boolean,false) and nullif(a->>'notes','') is null and a->>'feeding_time' is null and
  not coalesce((b->>'fasting')::boolean,false) and nullif(b->>'notes','') is null and b->>'feeding_time' is null then
  return null;
 end if;
 if tg_op='UPDATE' and a is not distinct from b then return null; end if;
 if tg_table_name='ponds' then p.id:=(r->>'id')::uuid; p.farm_id:=(r->>'farm_id')::uuid; p.name:=r->>'name';
 elsif tg_table_name='pond_nursery_transfers' then
  select * into p from public.ponds where id=(r->>'source_pond_id')::uuid;
  related:=(r->>'destination_pond_id')::uuid; related_name:=r->>'destination_name_snapshot';
  if a is not null then a:=a||jsonb_build_object('source_pond',r->>'source_name_snapshot','destination_pond',related_name); end if;
  if b is not null then b:=b||jsonb_build_object('source_pond',to_jsonb(old)->>'source_name_snapshot',
   'destination_pond',to_jsonb(old)->>'destination_name_snapshot'); end if;
 else select * into p from public.ponds where id=(r->>'pond_id')::uuid;
 end if;
 -- Child cascades after deleting a pond must not create incomplete events.
 if p.id is null or p.farm_id is null then return null; end if;
 if a is not null then a:=a||jsonb_build_object('pond_name',p.name); end if;
 if b is not null then b:=b||jsonb_build_object('pond_name',case when tg_table_name='ponds' then to_jsonb(old)->>'name' else p.name end); end if;
 src:=coalesce(r->>'id',concat_ws(':',r->>'pond_id',r->>'crop_id',r->>'feed_date'));
 key:=txid_current()::text||':'||tg_table_name||':'||src;
 kind:=case tg_op when 'INSERT' then 'Add' when 'UPDATE' then 'Edit' else 'Delete' end;
 select * into old_event from public.pond_activity_events where event_key=key for update;
 if found then
  -- Several writes to one business row in a transaction make one final event.
  b:=old_event.before_value;
  if b is null and a is null then delete from public.pond_activity_events where event_key=key; return null; end if;
  kind:=case when b is null then 'Add' when a is null then 'Delete' else 'Edit' end;
  if a is not distinct from b then delete from public.pond_activity_events where event_key=key; return null; end if;
  update public.pond_activity_events set after_value=a,activity_type=kind,
   category=coalesce(a,b)->>'category',pond_name=p.name where event_key=key;
  return null;
 end if;
 select nullif(btrim(full_name),'') into actor from public.profiles where id=auth.uid();
 insert into public.pond_activity_events(event_key,transaction_id,source_table,source_id,
  farm_id,pond_id,related_pond_id,pond_name,related_pond_name,crop_id,activity_type,category,
  actor_name,before_value,after_value,financial_only)
 values(key,txid_current(),tg_table_name,src,p.farm_id,p.id,related,p.name,related_name,
  coalesce(nullif(r->>'crop_id',''),nullif(r->>'source_crop_id',''))::uuid,kind,
  coalesce(a,b)->>'category',coalesce(actor,case when auth.uid() is null then 'System' else 'Name not recorded' end),
  b,a,tg_table_name='manual_expenses');
 return null;
end $$;

create or replace function public.reset_farm_data(p_request uuid,p_farm uuid,p_confirmation text)
returns uuid language plpgsql security definer set search_path='' as $$
declare f public.farms; old_request public.farm_reset_requests; next_id uuid;
 new_farm uuid:=gen_random_uuid(); farm_ids uuid[]; pond_ids uuid[]; crop_ids uuid[]; product_ids uuid[];
 block_keys text[]; seed_ids uuid[]; feed_ids uuid[]; entity_count integer; entities uuid[]; deleted jsonb; target record;
 inventory_setting text:=coalesce(current_setting('aqualedger.inventory_write',true),'');
 inline_setting text:=coalesce(current_setting('aqualedger.inline_record_write',true),'');
begin
 if not public.has_app_data_access() then raise exception 'Active farm access required.' using errcode='42501'; end if;
 if p_request is null then raise exception 'Choose a reset request.' using errcode='22023'; end if;
 -- Serialize this owner's resets without blocking FK checks from an in-flight
 -- pond report/preparation writer while reset waits for that writer's pond.
 perform 1 from public.profiles where id=auth.uid() for no key update;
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
 -- Activity inserts check their farm FK after locking their pond. KEY SHARE
 -- from that check must coexist while reset waits for the pond writer.
 select * into f from public.farms where id=p_farm for no key update;
 if f.id is null or f.owner_user_id<>auth.uid() or f.archived_at is not null then
  raise exception 'Only the farm owner can reset an active farm. Refresh your farm list.' using errcode='42501';
 end if;
 if p_confirmation is distinct from f.name then raise exception 'Type the farm name exactly to confirm the reset.' using errcode='22023'; end if;
 -- Include only proven reset ancestors, never independent farms with the same name.
 with recursive lineage(id) as (
  select f.id union select r.previous_farm_id from public.farm_reset_requests r join lineage l on r.new_farm_id=l.id where r.entered_by=auth.uid()
 ) select coalesce(array_agg(a.id),'{}') into farm_ids from public.farms a join lineage l on l.id=a.id where a.owner_user_id=auth.uid();
 perform id from public.farms where id=any(farm_ids) order by id for no key update;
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
 select coalesce(array_agg(distinct feed_product_id),'{}') into feed_ids
  from public.farm_feed_catalog_links where farm_id=any(farm_ids);
 perform id from public.feed_products where id=any(feed_ids) order by id for update;
 entities:=farm_ids||pond_ids||crop_ids||product_ids;
 -- Durable provenance includes records removed before this reset, even when
 -- their audit messages contain no snapshots. Composite request keys count too.
 select array(select distinct id from (
  select unnest(entities) id
  union select entity_id from public.farm_record_origins where farm_id=any(farm_ids)
  union select entry_id from public.store_purchase_deletions where farm_id=any(farm_ids)
  union select request_id from public.store_purchase_deletions where farm_id=any(farm_ids)
 ) ids) into entities;
 -- Upgrade older snapshots through explicit references, never free-text matches.
 loop
  entity_count:=cardinality(entities);
  select array(select distinct id from (
   select unnest(entities) id
   union select a.entity_id from public.audit_logs a where a.entity_id is not null and (
    public.farm_reset_json_references(a.before_json,entities) or
    public.farm_reset_json_references(a.after_json,entities))
  ) ids) into entities;
  exit when cardinality(entities)=entity_count;
 end loop;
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
 insert into public.farm_reset_requests(id,previous_farm_id,new_farm_id,entered_by,confirmation,cleanup_farm_ids,cleanup_pond_ids)
  values(p_request,f.id,new_farm,auth.uid(),p_confirmation,farm_ids,pond_ids);
 delete from public.store_activity_events where farm_id=new_farm;
 -- Activity also includes ponds/records deleted before this reset. Scope by
 -- farm, after all business deletions, while the protected reset scope is live.
 delete from public.pond_activity_events where farm_id=any(farm_ids);
 delete from public.farms where id=any(farm_ids);
 -- Shared/built-in catalog options survive; private definitions are forgotten
 -- only after the last farm and historical reference have gone.
 delete from public.feed_products catalog where catalog.id=any(feed_ids) and not catalog.platform_managed
  and not exists(select 1 from public.farm_feed_catalog_links l where l.feed_product_id=catalog.id)
  and not exists(select 1 from public.inventory_products p where p.feed_product_id=catalog.id)
  and not exists(select 1 from public.pond_feed_entries e where e.feed_product_id=catalog.id)
  and not exists(select 1 from public.feed_prices p where p.feed_product_id=catalog.id);
 delete from public.farm_reset_deletion_scope where transaction_id=txid_current() and actor_id=auth.uid();
 perform set_config('aqualedger.inventory_write',inventory_setting,true);
 perform set_config('aqualedger.inline_record_write',inline_setting,true);
 return new_farm;
end $$;

revoke all on function public.capture_pond_activity(),public.guard_reset_workspace_write()
 from public,anon,authenticated;
revoke all on function public.reset_farm_data(uuid,uuid,text) from public,anon;
grant execute on function public.reset_farm_data(uuid,uuid,text) to authenticated;
notify pgrst,'reload schema';
commit;
select 'SUCCESS: Farm reset now clears Pond Activity safely. Existing records were not changed.' as result;
