-- Purchase comparisons are immutable snapshots, independent of current stock.
begin;
alter table public.store_activity_events add column if not exists product_name text;
alter table public.store_activity_events add column if not exists before_value jsonb;
alter table public.store_activity_events add column if not exists after_value jsonb;
alter table public.store_activity_events add column if not exists details_saved boolean not null default false;

create index if not exists store_activity_edit_entry_revision on public.store_entry_edit_requests
 (entry_id,(coalesce((previous_value->>'revision')::integer,0)),created_at,id);

create or replace function public.store_activity_value(source text,r jsonb) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare p jsonb; f uuid; stamp timestamptz; tz text; result jsonb;
begin
 if r is null or r='null'::jsonb then return null; end if;
 if source='store_pl_records' then
  f:=(r->>'farm_id')::uuid;
  result:=jsonb_build_object('name','PL','category','Seed','unit','PL',
   'quantity',(r->>'purchased_pl')::numeric+(r->>'bonus_pl')::numeric,
   'purchased_pl',r->'purchased_pl','bonus_pl',r->'bonus_pl','each_price',r->'each_pl_price_rupees',
   'total_cost',r->'total_pl_price','transport_cost',r->'transportation_charges');
 elsif source='inventory_products' then
  f:=(r->>'farm_id')::uuid;
  return jsonb_strip_nulls(jsonb_build_object('name',r->'name','category',r->'category','unit',r->'unit',
   'package_weight',r->'package_weight','package_unit',r->'package_unit',
   'status',case when r->>'retired_at' is not null then 'Retired' when r->>'archived_at' is not null then 'Archived' else 'Available' end));
 else
  select to_jsonb(x),x.farm_id into p,f from public.inventory_products x where id=(r->>'product_id')::uuid;
  result:=jsonb_build_object('name',p->'name','category',p->'category','unit',p->'unit',
   'package_weight',p->'package_weight','package_unit',p->'package_unit',
   'quantity',r->'quantity','total_cost',coalesce(r->'total_cost',r->'cost'));
 end if;
 stamp:=coalesce((r->>'received_at')::timestamptz,(r->>'created_at')::timestamptz);
 select timezone into tz from public.farms where id=f;
 return jsonb_strip_nulls(result||jsonb_build_object('record_date',r->'record_date',
  'added_by',coalesce(nullif(r->>'actor_name_snapshot',''),(select full_name from public.profiles where id=(r->>'entered_by')::uuid)),
  'added_at',stamp,'added_display',to_char(stamp at time zone coalesce(tz,'Asia/Kolkata'),'DD Mon YYYY, HH24:MI')||' (farm time)'));
end $$;

create or replace function public.save_store_activity_details(k text,b jsonb,a jsonb) returns void
language sql security definer set search_path='' as $$
 update public.store_activity_events set product_name=coalesce(a->>'name',b->>'name'),
  before_value=b,after_value=a,details_saved=true where event_key=k and not details_saved
$$;

create or replace function public.capture_store_activity_details_row(source text,r jsonb,historical boolean default false)
returns void language plpgsql security definer set search_path='' as $$
declare k text:=source||':'||coalesce(r->>'id',r->>'entry_id'); target text;
 b jsonb; a jsonb; first_value jsonb; entry uuid; rev integer;
begin
 -- The existing capture handles access-independent actor snapshots and skips
 -- pond-linked PL records. This idempotent call also handles deferred ordering.
 perform public.capture_store_activity_row(source,r);
 if source in ('inventory_receipts','inventory_removals','store_pl_records') then
  a:=r;
  if historical then
   select previous_value into first_value from public.store_entry_edit_requests
    where entry_id=(r->>'id')::uuid order by (previous_value->>'revision')::integer nulls first,created_at,id limit 1;
   if first_value is not null then a:=first_value;
   elsif coalesce((r->>'revision')::integer,0)>0 then a:=null; end if;
  end if;
  perform public.save_store_activity_details(k,null,public.store_activity_value(source,a));
 elsif source='store_entry_edit_requests' then
  b:=r->'previous_value'; entry:=(r->>'entry_id')::uuid;
  target:=case r->'payload'->>0 when 'purchase' then 'inventory_receipts' when 'removal' then 'inventory_removals' else 'store_pl_records' end;
  rev:=coalesce((b->>'revision')::integer,0);
  -- The next correction's BEFORE image is this correction's AFTER image.
  -- Revision ordering handles equal timestamps and edits within one transaction.
  select previous_value into a from public.store_entry_edit_requests
   where entry_id=entry and coalesce((previous_value->>'revision')::integer,0)>rev
   order by (previous_value->>'revision')::integer,created_at,id limit 1;
  if a is null then select previous_value into a from public.store_purchase_deletions where entry_id=entry limit 1; end if;
  if a is null then select previous_value into a from public.store_lifecycle_requests
   where payload->>0='reverse_removal' and payload->>1=entry::text order by created_at limit 1; end if;
  if a is null then execute format('select to_jsonb(x) from public.%I x where id=$1',target) into a using entry; end if;
  -- Under SET CONSTRAINTS IMMEDIATE the journal can run before the UPDATE.
  -- A target-row trigger retries after the revision has actually advanced.
  if a is not null and coalesce((a->>'revision')::integer,0)<=rev then return; end if;
  perform public.save_store_activity_details(k,public.store_activity_value(target,b),public.store_activity_value(target,a));
 elsif source='store_purchase_deletions' then
  k:=source||':'||(r->>'kind')||':'||(r->>'entry_id');
  target:=case when r->>'kind'='purchase' then 'inventory_receipts' else 'store_pl_records' end;
  perform public.save_store_activity_details(k,public.store_activity_value(target,r->'previous_value'),null);
  perform public.capture_store_activity_details_row(target,r->'previous_value',true);
 elsif source='store_lifecycle_requests' then
  b:=r->'previous_value';
  if r->'payload'->>0='reverse_removal' then
   perform public.save_store_activity_details(k,public.store_activity_value('inventory_removals',b),null);
   perform public.capture_store_activity_details_row('inventory_removals',b,true);
  elsif r->'payload'->>0='block' then
   a:=public.store_activity_value('inventory_receipts',b);
   perform public.save_store_activity_details(k,a||jsonb_build_object('availability',case when b->>'usage_blocked_at' is null then 'Available' else 'Blocked' end),
    a||jsonb_build_object('availability',case when (r->'payload'->>2)::boolean then 'Blocked' else 'Available' end));
  end if;
 elsif source='audit_logs' and r->>'action' in ('STORE_VARIANT_RETIRED','STORE_VARIANT_RESTORED') then
  if r->'before_json' is not null and r->'before_json'<>'null'::jsonb then
   b:=public.store_activity_value('inventory_products',r->'before_json');
   a:=public.store_activity_value('inventory_products',r->'after_json');
  else
   select public.store_activity_value('inventory_products',to_jsonb(p)) into a from public.inventory_products p where id=(r->>'entity_id')::uuid;
   -- Older logs prove the retirement transition, not other visibility states.
   b:=(a-'status')||jsonb_build_object('status',case when r->>'action'='STORE_VARIANT_RETIRED' then 'Available for purchases' else 'Retired' end);
   a:=(a-'status')||jsonb_build_object('status',case when r->>'action'='STORE_VARIANT_RETIRED' then 'Retired' else 'Available for purchases' end);
  end if;
  perform public.save_store_activity_details(k,b,a);
 elsif source='farm_reset_requests' then
  select jsonb_build_object('name',name,'status','Operational data cleared; setup and team kept') into a from public.farms where id=(r->>'new_farm_id')::uuid;
  perform public.save_store_activity_details(k,null,a);
 end if;
end $$;

create or replace function public.capture_store_activity_details() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 perform public.capture_store_activity_details_row(tg_table_name,to_jsonb(new)); return new;
end $$;
-- Creation values are captured from INSERT's NEW image, never from a later row.
do $$ declare t text; begin
 foreach t in array array['inventory_receipts','inventory_removals'] loop
  execute format('drop trigger if exists store_activity_details on public.%I',t);
  execute format('create trigger store_activity_details after insert on public.%I for each row execute function public.capture_store_activity_details()',t);
 end loop;
 foreach t in array array['store_pl_records','store_entry_edit_requests','store_purchase_deletions','store_lifecycle_requests','audit_logs','farm_reset_requests'] loop
  execute format('drop trigger if exists store_activity_details on public.%I',t);
  execute format('create constraint trigger store_activity_details after insert on public.%I deferrable initially deferred for each row execute function public.capture_store_activity_details()',t);
 end loop;
end $$;

create or replace function public.capture_store_activity_edit_values() returns trigger
language plpgsql security definer set search_path='' as $$
declare r record;
begin
 if new.revision>old.revision then
  for r in select to_jsonb(x) value from public.store_entry_edit_requests x
   where entry_id=new.id and coalesce((previous_value->>'revision')::integer,0)=old.revision loop
   perform public.capture_store_activity_details_row('store_entry_edit_requests',r.value);
  end loop;
 end if;
 return new;
end $$;
do $$ declare t text; begin
 foreach t in array array['inventory_receipts','inventory_removals','store_pl_records'] loop
  execute format('drop trigger if exists store_activity_edit_values on public.%I',t);
  execute format('create trigger store_activity_edit_values after update on public.%I for each row execute function public.capture_store_activity_edit_values()',t);
 end loop;
end $$;

create or replace function public.capture_store_product_details() returns trigger
language plpgsql security definer set search_path='' as $$
declare kind text; stamp timestamptz;
begin
 if new.archived_at is distinct from old.archived_at then
  kind:=case when new.archived_at is null then 'product_restored' else 'product_archived' end;
  stamp:=coalesce(new.archived_at,old.archived_at);
  perform public.save_store_activity_details('product:'||new.id||':'||kind||':'||extract(epoch from stamp),
   public.store_activity_value('inventory_products',to_jsonb(old)),public.store_activity_value('inventory_products',to_jsonb(new)));
 end if;
 return new;
end $$;
drop trigger if exists store_activity_product_details on public.inventory_products;
create trigger store_activity_product_details after update of archived_at on public.inventory_products
 for each row execute function public.capture_store_product_details();

create or replace function public.set_store_variant_retired(p_farm uuid,p_product uuid,p_retired boolean)
returns void language plpgsql security definer set search_path='' as $$
declare previous public.inventory_products; next_value public.inventory_products;
begin
 if not public.owns_inventory_farm(p_farm) then raise exception 'Only the farm owner can retire or restore pack options.' using errcode='42501'; end if;
 if p_retired is null then raise exception 'Choose retire or restore.' using errcode='22023'; end if;
 perform 1 from public.farms where id=p_farm for update;
 select * into previous from public.inventory_products where id=p_product and farm_id=p_farm for update;
 if not found then raise exception 'This pack option no longer exists.' using errcode='22023'; end if;
 if (previous.retired_at is not null)=p_retired then return; end if;
 update public.inventory_products set retired_at=case when p_retired then clock_timestamp() end where id=p_product returning * into next_value;
 insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,created_at,before_json,after_json)
  values(auth.uid(),case when p_retired then 'STORE_VARIANT_RETIRED' else 'STORE_VARIANT_RESTORED' end,'inventory_product',p_product,clock_timestamp(),to_jsonb(previous),to_jsonb(next_value));
end $$;

-- Recover only states supported by durable journals. Existing captured images
-- are never replaced on retry, backfill or later migration application.
do $$ declare t text; r record; v jsonb; begin
 foreach t in array array['inventory_receipts','inventory_removals','store_pl_records','store_entry_edit_requests',
  'store_purchase_deletions','store_lifecycle_requests','audit_logs','farm_reset_requests'] loop
  for r in execute format('select to_jsonb(x) value from public.%I x',t) loop
   perform public.capture_store_activity_details_row(t,r.value,true);
  end loop;
 end loop;
 for r in select e.event_key,e.activity_type,p.* from public.store_activity_events e join public.inventory_products p
  on split_part(e.event_key,':',2)=p.id::text where e.event_key like 'product:%' and not e.details_saved loop
  v:=public.store_activity_value('inventory_products',to_jsonb(r))-'status';
  perform public.save_store_activity_details(r.event_key,v||jsonb_build_object('status',case when r.activity_type='product_archived' then 'Visible in Store' else 'Archived' end),
   v||jsonb_build_object('status',case when r.activity_type='product_archived' then 'Archived' else 'Visible in Store' end));
 end loop;
end $$;

create or replace function public.get_store_activity(
 p_farm uuid,p_before_at timestamptz default null,p_before_key text default null,p_limit integer default 61
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; tz text; prices boolean;
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted.' using errcode='42501'; end if;
 select timezone into tz from public.farms where id=p_farm and archived_at is null;
 if not found then raise exception 'This farm has been reset. Reopen Store.' using errcode='22023'; end if;
 if (p_before_at is null)<>(p_before_key is null) then raise exception 'Reopen Activity to load its history.' using errcode='22023'; end if;
 prices:=public.owns_inventory_farm(p_farm);
 select coalesce(jsonb_agg(to_jsonb(x) order by x.occurred_at desc,x.event_key desc),'[]'::jsonb) into result
 from (select event_key,activity_type,occurred_at,actor_name,product_name,
  case when prices then before_value else before_value-array['total_cost','transport_cost','each_price'] end before_value,
  case when prices then after_value else after_value-array['total_cost','transport_cost','each_price'] end after_value,
  to_char(occurred_at at time zone tz,'YYYY-MM-DD') activity_date,
  to_char(occurred_at at time zone tz,'HH24:MI') activity_time
  from public.store_activity_events where farm_id=p_farm and
   (p_before_at is null or (occurred_at,event_key)<(p_before_at,p_before_key))
  order by occurred_at desc,event_key desc limit greatest(1,least(coalesce(p_limit,61),101))) x;
 return result;
end $$;
-- Helpers and the underlying journal remain private.
revoke all on function public.store_activity_value(text,jsonb),public.save_store_activity_details(text,jsonb,jsonb),
 public.capture_store_activity_details_row(text,jsonb,boolean),public.capture_store_activity_details(),
 public.capture_store_activity_edit_values(),public.capture_store_product_details() from public,anon,authenticated;
revoke all on function public.get_store_activity(uuid,timestamptz,text,integer),public.set_store_variant_retired(uuid,uuid,boolean) from public,anon;
grant execute on function public.get_store_activity(uuid,timestamptz,text,integer),public.set_store_variant_retired(uuid,uuid,boolean) to authenticated;
notify pgrst,'reload schema';
commit;
