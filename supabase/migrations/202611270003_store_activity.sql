-- Immutable Store activity. Events commit with the business operation, survive
-- deletion, and use change time rather than the user-entered accounting date.
begin;
create table if not exists public.store_activity_events (
 event_key text primary key,
 farm_id uuid not null references public.farms(id),
 activity_type text not null,
 occurred_at timestamptz not null,
 actor_name text not null
);
create index if not exists store_activity_farm_time
 on public.store_activity_events(farm_id,occurred_at desc,event_key desc);
alter table public.store_activity_events enable row level security;
revoke all on public.store_activity_events from public,anon,authenticated;

create or replace function public.append_store_activity(
 p_key text,p_farm uuid,p_type text,p_at timestamptz,p_actor uuid,p_name text default null
) returns void language sql security definer set search_path='' as $$
 insert into public.store_activity_events(event_key,farm_id,activity_type,occurred_at,actor_name)
 select p_key,p_farm,p_type,p_at,coalesce(nullif(btrim(p_name),''),
  (select nullif(btrim(full_name),'') from public.profiles where id=p_actor),'Name not recorded')
 where p_farm is not null and p_at is not null
 on conflict(event_key) do nothing
$$;
revoke all on function public.append_store_activity(text,uuid,text,timestamptz,uuid,text)
 from public,anon,authenticated;

-- Audit journals identify explicit corrections, so FIFO repricing and automatic
-- balance updates never masquerade as another user's edit.
create or replace function public.capture_store_activity_row(p_source text,r jsonb)
returns void language plpgsql security definer set search_path='' as $$
declare f uuid; kind text; at_time timestamptz; actor uuid; snapshot text;
 v_id text:=coalesce(r->>'id',r->>'entry_id'); key text;
begin
 actor:=nullif(r->>'entered_by','')::uuid;
 snapshot:=r->>'actor_name_snapshot';
 at_time:=nullif(r->>'created_at','')::timestamptz;
 f:=nullif(r->>'farm_id','')::uuid;
 key:=p_source||':'||v_id;
 if p_source in ('inventory_receipts','inventory_removals') then
  select farm_id into f from public.inventory_products where id=(r->>'product_id')::uuid;
  kind:=case when p_source='inventory_receipts' then 'purchase_added' else 'stock_removed' end;
  if p_source='inventory_receipts' then at_time:=(r->>'received_at')::timestamptz; end if;
 elsif p_source='store_pl_records' then
  -- Pond stocking and cycle corrections are recorded in pond history. This
  -- deferred check runs after their linked records exist in the transaction.
  if r->>'cycle_edit_request_id' is not null or
   exists(select 1 from public.pond_seed_stockings where request_key=(r->>'id')::uuid) or
   exists(select 1 from public.manual_expenses where store_pl_record_id=(r->>'id')::uuid) then return; end if;
  kind:=case when (r->>'removing')::boolean then 'stock_removed' else 'purchase_added' end;
 elsif p_source='store_entry_edit_requests' then
  kind:=case when r->'payload'->>0='removal' or
   (r->'payload'->>0='pl' and (r->'previous_value'->>'removing')::boolean)
   then 'stock_removal_edited' else 'purchase_edited' end;
 elsif p_source='store_purchase_deletions' then
  key:=p_source||':'||(r->>'kind')||':'||(r->>'entry_id');
  kind:='purchase_deleted';
  perform public.capture_store_activity_row(case when r->>'kind'='purchase'
   then 'inventory_receipts' else 'store_pl_records' end,r->'previous_value');
 elsif p_source='store_lifecycle_requests' then
  if r->'payload'->>0='reverse_removal' then
   kind:='stock_removal_reversed';
   perform public.capture_store_activity_row('inventory_removals',r->'previous_value');
  elsif r->'payload'->>0='block' then
   if (r->'payload'->>2)::boolean = (r->'previous_value'->>'usage_blocked_at' is not null) then return; end if;
   kind:=case when (r->'payload'->>2)::boolean then 'stock_blocked' else 'stock_unblocked' end;
  else return; end if;
 elsif p_source='farm_reset_requests' then
  f:=(r->>'new_farm_id')::uuid; kind:='farm_reset';
 elsif p_source='audit_logs' then
  if r->>'action' not in ('STORE_VARIANT_RETIRED','STORE_VARIANT_RESTORED') then return; end if;
  select farm_id into f from public.inventory_products where id=(r->>'entity_id')::uuid;
  actor:=(r->>'actor_user_id')::uuid;
  kind:=case when r->>'action'='STORE_VARIANT_RETIRED' then 'pack_retired' else 'pack_restored' end;
 else return;
 end if;
 perform public.append_store_activity(key,f,kind,at_time,actor,snapshot);
end $$;
revoke all on function public.capture_store_activity_row(text,jsonb) from public,anon,authenticated;

create or replace function public.capture_store_activity() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 perform public.capture_store_activity_row(tg_table_name,to_jsonb(new));
 return new;
end $$;
revoke all on function public.capture_store_activity() from public,anon,authenticated;
do $$ declare t text; begin
 foreach t in array array['inventory_receipts','inventory_removals','store_entry_edit_requests',
  'store_purchase_deletions','store_lifecycle_requests','farm_reset_requests','audit_logs'] loop
  execute format('drop trigger if exists store_activity_capture on public.%I',t);
  execute format('create trigger store_activity_capture after insert on public.%I for each row execute function public.capture_store_activity()',t);
 end loop;
end $$;
drop trigger if exists store_activity_capture on public.store_pl_records;
create constraint trigger store_activity_capture after insert on public.store_pl_records
 deferrable initially deferred for each row execute function public.capture_store_activity();

create or replace function public.capture_store_product_activity() returns trigger
language plpgsql security definer set search_path='' as $$
declare kind text; stamp timestamptz;
begin
 if new.archived_at is distinct from old.archived_at then
  kind:=case when new.archived_at is null then 'product_restored' else 'product_archived' end;
  stamp:=coalesce(new.archived_at,old.archived_at);
  perform public.append_store_activity('product:'||new.id||':'||kind||':'||extract(epoch from stamp),
   new.farm_id,kind,clock_timestamp(),coalesce(new.archived_by,auth.uid()));
 end if;
 return new;
end $$;
revoke all on function public.capture_store_product_activity() from public,anon,authenticated;
drop trigger if exists store_activity_product on public.inventory_products;
create trigger store_activity_product after update of archived_at on public.inventory_products
 for each row execute function public.capture_store_product_activity();

-- Retirement already has a durable audit source, including prior restores.
-- A repeated request to keep the same state produces no extra activity.
create or replace function public.set_store_variant_retired(p_farm uuid,p_product uuid,p_retired boolean)
returns void language plpgsql security definer set search_path='' as $$
declare previous public.inventory_products;
begin
 if not public.owns_inventory_farm(p_farm) then raise exception 'Only the farm owner can retire or restore pack options.' using errcode='42501'; end if;
 if p_retired is null then raise exception 'Choose retire or restore.' using errcode='22023'; end if;
 perform 1 from public.farms where id=p_farm for update;
 select * into previous from public.inventory_products where id=p_product and farm_id=p_farm for update;
 if not found then raise exception 'This pack option no longer exists.' using errcode='22023'; end if;
 if (previous.retired_at is not null)=p_retired then return; end if;
 update public.inventory_products set retired_at=case when p_retired then clock_timestamp() end where id=p_product;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,created_at)
  values(auth.uid(),case when p_retired then 'STORE_VARIANT_RETIRED' else 'STORE_VARIANT_RESTORED' end,'inventory_product',p_product,clock_timestamp());
end $$;
revoke all on function public.set_store_variant_retired(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function public.set_store_variant_retired(uuid,uuid,boolean) to authenticated;

-- Recover the historical actions for which durable timestamps already exist.
-- Reapplying the migration is safe; original actor snapshots remain unchanged.
do $$ declare t text; r record; begin
 foreach t in array array['inventory_receipts','inventory_removals','store_pl_records',
  'store_entry_edit_requests','store_purchase_deletions','store_lifecycle_requests','farm_reset_requests','audit_logs'] loop
  for r in execute format('select to_jsonb(x) value from public.%I x',t) loop
   perform public.capture_store_activity_row(t,r.value);
  end loop;
 end loop;
 for r in select * from public.inventory_products where archived_at is not null loop
  perform public.append_store_activity('product:'||r.id||':product_archived:'||extract(epoch from r.archived_at),
   r.farm_id,'product_archived',r.archived_at,r.archived_by);
 end loop;
end $$;

create or replace function public.get_store_activity(
 p_farm uuid,p_before_at timestamptz default null,p_before_key text default null,p_limit integer default 61
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; tz text;
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted.' using errcode='42501'; end if;
 select timezone into tz from public.farms where id=p_farm and archived_at is null;
 if not found then raise exception 'This farm has been reset. Reopen Store.' using errcode='22023'; end if;
 if (p_before_at is null)<>(p_before_key is null) then
  raise exception 'Reopen Activity to load its history.' using errcode='22023'; end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.occurred_at desc,x.event_key desc),'[]'::jsonb) into result
 from (select event_key,activity_type,occurred_at,actor_name,
  to_char(occurred_at at time zone tz,'YYYY-MM-DD') activity_date,
  to_char(occurred_at at time zone tz,'HH24:MI') activity_time
  from public.store_activity_events where farm_id=p_farm and
   (p_before_at is null or (occurred_at,event_key)<(p_before_at,p_before_key))
  order by occurred_at desc,event_key desc limit greatest(1,least(coalesce(p_limit,61),101))) x;
 return result;
end $$;
revoke all on function public.get_store_activity(uuid,timestamptz,text,integer) from public,anon,authenticated;
grant execute on function public.get_store_activity(uuid,timestamptz,text,integer) to authenticated;
notify pgrst,'reload schema';
commit;
