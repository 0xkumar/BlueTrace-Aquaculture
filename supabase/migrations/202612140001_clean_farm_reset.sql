-- Farm-local definitions and durable deletion provenance make reset complete.
-- Existing ambiguous catalog rows are protected; new Store-created definitions
-- are explicitly separated from platform-managed choices.
begin;
do $$ begin
 if not exists(select 1 from information_schema.columns where table_schema='public'
  and table_name='feed_products' and column_name='platform_managed') then
alter table public.feed_products add column platform_managed boolean not null default true;
-- Recognize old definitions positively created in a Store transaction: the
-- catalog and the first farm product share the same transaction timestamp.
-- Admin-form entries have a species scope; priced/staged entries stay managed.
update public.feed_products catalog set platform_managed=false
 where catalog.species_scope is null and catalog.stage is null
 and not exists(select 1 from public.feed_prices price where price.feed_product_id=catalog.id)
 and exists(select 1 from public.inventory_products product
  where product.feed_product_id=catalog.id and product.category='Feed'
   and product.created_at=catalog.created_at and product.brand=catalog.brand
   and catalog.product_name='Feed '||coalesce(product.feed_code,product.feed_number::text));

update public.feed_products set platform_managed=false where stage in ('FARMER_MANUAL','FARMER_MANUAL_NAME');
 end if;
end $$;
alter table public.feed_products alter column platform_managed set default false;
alter table public.farm_reset_requests add column if not exists cleanup_farm_ids uuid[] not null default '{}';
alter table public.farm_reset_requests add column if not exists cleanup_pond_ids uuid[] not null default '{}';

create table if not exists public.farm_feed_catalog_links (
 farm_id uuid not null,
 feed_product_id uuid not null references public.feed_products(id) on delete cascade,
 primary key(farm_id,feed_product_id)
);
create table if not exists public.farm_record_origins (
 farm_id uuid not null,
 entity_id uuid not null,
 primary key(farm_id,entity_id)
);
alter table public.farm_feed_catalog_links enable row level security;
alter table public.farm_record_origins enable row level security;
revoke all on public.farm_feed_catalog_links,public.farm_record_origins from public,anon,authenticated;
create index if not exists farm_feed_catalog_links_feed on public.farm_feed_catalog_links(feed_product_id);
-- Metadata writes must not acquire a new farm FK lock after an operational
-- writer has already locked its pond. Farm deletion removes metadata explicitly.
create or replace function public.clear_deleted_farm_metadata() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 delete from public.farm_record_origins where farm_id=old.id;
 delete from public.farm_feed_catalog_links where farm_id=old.id;
 return old;
end $$;
revoke all on function public.clear_deleted_farm_metadata() from public,anon,authenticated;
drop trigger if exists clear_deleted_farm_metadata on public.farms;
create trigger clear_deleted_farm_metadata after delete on public.farms
 for each row execute function public.clear_deleted_farm_metadata();


create or replace function public.farm_reset_record_farm(r jsonb) returns uuid
language plpgsql stable security definer set search_path='' as $$
declare f uuid; p uuid; product uuid; crop uuid; ref uuid;
begin
 f:=nullif(r->>'farm_id','')::uuid;
 if f is not null then return f; end if;
 p:=coalesce(nullif(r->>'pond_id',''),nullif(r->>'source_pond_id',''),nullif(r->>'destination_pond_id',''))::uuid;
 if p is not null then select farm_id into f from public.ponds where id=p; end if;
 if f is not null then return f; end if;
 crop:=coalesce(nullif(r->>'crop_id',''),nullif(r->>'source_crop_id',''))::uuid;
 if crop is not null then select p.farm_id into f from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id where c.id=crop; end if;
 if f is not null then return f; end if;
 product:=coalesce(nullif(r->>'product_id',''),nullif(r->>'inventory_product_id',''))::uuid;
 ref:=nullif(r->>'receipt_id','')::uuid;
 if product is null and ref is not null then select product_id into product from public.inventory_receipts where id=ref; end if;
 if product is not null then select farm_id into f from public.inventory_products where id=product; end if;
 if f is not null then return f; end if;
 ref:=nullif(r->>'store_pl_record_id','')::uuid;
 if ref is not null then select farm_id into f from public.store_pl_records where id=ref; end if;
 if f is not null then return f; end if;
 ref:=nullif(r->>'farm_member_id','')::uuid;
 if ref is not null then select farm_id into f from public.farm_members where id=ref; end if;
 if f is not null then return f; end if;
 ref:=nullif(r->>'seed_agreement_id','')::uuid;
 if ref is not null then select farm_id into f from public.seed_agreements where id=ref; end if;
 if f is not null then return f; end if;
 ref:=nullif(r->>'harvest_id','')::uuid;
 if ref is not null then select p.farm_id into f from public.harvests h join public.ponds p on p.id=h.pond_id where h.id=ref; end if;
 if f is not null then return f; end if;
 ref:=nullif(r->>'opportunity_id','')::uuid;
 if ref is not null then select p.farm_id into f from public.harvest_opportunities h join public.ponds p on p.id=h.pond_id where h.id=ref; end if;
 if f is not null then return f; end if;
 ref:=nullif(r->>'invite_id','')::uuid;
 if ref is not null then select p.farm_id into f from public.harvest_invites i join public.harvest_opportunities h on h.id=i.opportunity_id join public.ponds p on p.id=h.pond_id where i.id=ref; end if;
 return f;
end $$;
revoke all on function public.farm_reset_record_farm(jsonb) from public,anon,authenticated;

create or replace function public.remember_farm_record_origin() returns trigger
language plpgsql security definer set search_path='' as $$
declare r jsonb; f uuid; entity uuid; feed uuid;
begin
 r:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
 f:=public.farm_reset_record_farm(r);
 entity:=case when r->>'id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then (r->>'id')::uuid end;
 if f is not null and entity is not null then
  insert into public.farm_record_origins values(f,entity) on conflict do nothing;
 end if;
 feed:=nullif(r->>'feed_product_id','')::uuid;
 if f is not null and feed is not null then
  insert into public.farm_feed_catalog_links values(f,feed) on conflict do nothing;
 end if;
 if tg_op='DELETE' then return old; else return new; end if;
end $$;
revoke all on function public.remember_farm_record_origin() from public,anon,authenticated;

do $$ declare tab text; begin
 foreach tab in array array[
  'ponds','farm_members','farm_invitations','inventory_products','inventory_receipts',
  'inventory_usage','inventory_removals','inventory_allocations','inventory_removal_allocations',
  'pond_crop_cycles','pond_preparations','pond_seed_stockings','pond_nursery_transfers',
  'pond_nursery_transfer_allocations','pond_feed_entries','pond_application_entries',
  'manual_expenses','count_samples','pond_metric_snapshots','pond_growth_observations',
  'pond_tray_checks','pond_water_reports','pond_vibrio_reports','pond_harvest_records',
  'store_pl_records','store_pl_cost_movements','store_pl_removal_requests','pond_cycle_edit_requests',
  'store_entry_edit_requests','store_lifecycle_requests','farmer_report_selections',
  'seed_agreements','seed_pond_allocations','buyer_deals','harvests','harvest_submissions',
  'harvest_finalizations','harvest_opportunities','harvest_invites','harvest_messages'
 ] loop
  execute format('insert into public.farm_record_origins(farm_id,entity_id) select public.farm_reset_record_farm(to_jsonb(r)),(to_jsonb(r)->>''id'')::uuid from public.%I r where to_jsonb(r)->>''id'' ~* ''^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'' and public.farm_reset_record_farm(to_jsonb(r)) is not null on conflict do nothing',tab);
  execute format('drop trigger if exists remember_farm_record_origin on public.%I',tab);
  execute format('create trigger remember_farm_record_origin after insert or update on public.%I for each row execute function public.remember_farm_record_origin()',tab);
  execute format('drop trigger if exists remember_deleted_farm_record_origin on public.%I',tab);
  execute format('create trigger remember_deleted_farm_record_origin before delete on public.%I for each row execute function public.remember_farm_record_origin()',tab);
 end loop;
end $$;
insert into public.farm_feed_catalog_links
 select farm_id,feed_product_id from public.inventory_products where feed_product_id is not null
 union select p.farm_id,e.feed_product_id from public.pond_feed_entries e join public.ponds p on p.id=e.pond_id
 on conflict do nothing;

-- Match typed references, including snapshots nested in request payloads. Never
-- treat arbitrary text containing another farm's UUID as ownership evidence.
create or replace function public.farm_reset_json_references(r jsonb,ids uuid[]) returns boolean
language plpgsql immutable set search_path='' as $$
declare k text; v jsonb; text_value text;
begin
 if r is null then return false; end if;
 if jsonb_typeof(r)='object' then
  for k,v in select * from jsonb_each(r) loop
   if k=any(array['id','farm_id','p_farm','p_farm_id','farm','pond_id','source_pond_id',
    'destination_pond_id','crop_id','source_crop_id','destination_crop_id','product_id',
    'inventory_product_id','receipt_id','entry_id','entity_id','store_pl_record_id',
    'cycle_edit_request_id','seed_agreement_id','harvest_id','opportunity_id','invite_id'])
    and jsonb_typeof(v)='string' then
    text_value:=v#>>'{}';
    if text_value ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     and text_value::uuid=any(ids) then return true; end if;
   end if;
   if jsonb_typeof(v) in ('object','array') and public.farm_reset_json_references(v,ids) then return true; end if;
  end loop;
 elsif jsonb_typeof(r)='array' then
  for v in select * from jsonb_array_elements(r) loop
   if public.farm_reset_json_references(v,ids) then return true; end if;
  end loop;
 end if;
 return false;
end $$;
revoke all on function public.farm_reset_json_references(jsonb,uuid[]) from public,anon,authenticated;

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

-- Read-only recovery lets a device finish local cleanup after a lost response;
-- it never starts a reset which has not already committed.
create or replace function public.get_farm_reset_cleanup(p_request uuid,p_farm uuid,p_confirmation text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare saved public.farm_reset_requests; current_farm uuid; next_farm uuid; farms uuid[]; ponds uuid[];
begin
 if not public.has_app_data_access() then raise exception 'Active farm access required.' using errcode='42501'; end if;
 select * into saved from public.farm_reset_requests where id=p_request;
 if not found then return null; end if;
 if saved.entered_by is distinct from auth.uid() or saved.previous_farm_id is distinct from p_farm
  or saved.confirmation is distinct from p_confirmation then
  raise exception 'This reset request was already used with different details.' using errcode='22023';
 end if;
 current_farm:=saved.new_farm_id;
 loop
  select new_farm_id into next_farm from public.farm_reset_requests
   where previous_farm_id=current_farm and entered_by=auth.uid() order by created_at desc limit 1;
  exit when not found;
  current_farm:=next_farm;
 end loop;
 with recursive lineage(id) as (
  select current_farm union select r.previous_farm_id from public.farm_reset_requests r
   join lineage l on r.new_farm_id=l.id where r.entered_by=auth.uid()
 ) select array(select distinct unnest(r.cleanup_farm_ids||array[r.previous_farm_id])
  from public.farm_reset_requests r join lineage l on r.new_farm_id=l.id where r.entered_by=auth.uid()),
  array(select distinct unnest(r.cleanup_pond_ids) from public.farm_reset_requests r
   join lineage l on r.new_farm_id=l.id where r.entered_by=auth.uid()) into farms,ponds;
 return jsonb_build_object('farm_id',current_farm,'previous_farm_ids',farms,'pond_ids',ponds);
end $$;
revoke all on function public.get_farm_reset_cleanup(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.get_farm_reset_cleanup(uuid,uuid,text) to authenticated;

-- A distinct endpoint prevents new apps reporting success against older SQL.
create or replace function public.reset_farm_data_cleanly(p_request uuid,p_farm uuid,p_confirmation text)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
begin
 perform public.reset_farm_data(p_request,p_farm,p_confirmation);
 return public.get_farm_reset_cleanup(p_request,p_farm,p_confirmation);
end $$;
revoke all on function public.reset_farm_data_cleanly(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.reset_farm_data_cleanly(uuid,uuid,text) to authenticated;
notify pgrst,'reload schema';
commit;
