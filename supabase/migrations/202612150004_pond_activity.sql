-- Complete future Pond Activity only. Older audit_logs are deliberately not
-- imported: their RECORD_SAVED/DELETED rows often have no usable snapshots.
begin;
set local lock_timeout = '5s';

create table if not exists public.pond_activity_events (
 event_key text primary key,
 transaction_id bigint not null,
 source_table text not null,
 source_id text not null,
 farm_id uuid not null references public.farms(id),
 -- No pond/crop foreign key: deleting a business record must retain its history.
 pond_id uuid not null,
 related_pond_id uuid,
 pond_name text not null,
 related_pond_name text,
 crop_id uuid,
 activity_type text not null check(activity_type in ('Add','Edit','Delete')),
 category text not null,
 occurred_at timestamptz not null default clock_timestamp(),
 actor_name text not null,
 before_value jsonb,
 after_value jsonb,
 financial_only boolean not null default false,
 check ((activity_type='Add' and before_value is null and after_value is not null)
     or (activity_type='Edit' and before_value is not null and after_value is not null)
     or (activity_type='Delete' and before_value is not null and after_value is null))
);
create index if not exists pond_activity_farm_time
 on public.pond_activity_events(farm_id,occurred_at desc,event_key desc);
alter table public.pond_activity_events enable row level security;
revoke all on public.pond_activity_events from public,anon,authenticated;

-- An allow-list prevents internal IDs, revision metadata and calculated
-- inventory/biomass/cost changes from becoming user edits or leaking in details.
create or replace function public.pond_activity_value(p_source text,r jsonb)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v jsonb; fields text[]; category text; product text; q numeric; unit text;
 record_day text; stock public.inventory_products; k text;
begin
 if r is null then return null; end if;
 case p_source
 when 'ponds' then
  category:='Pond'; product:=r->>'name';
  fields:=array['name','species','area','area_unit','depth','depth_unit','location_text','notes',
   'boundary_geojson','map_boundary_geojson','pin_latitude','pin_longitude'];
 when 'pond_crop_cycles' then
  category:='Cycle'; product:=coalesce(nullif(r->>'crop_name',''),'Cycle');
  record_day:=r->>'stocking_date';
  fields:=array['crop_name','cycle_number','species','stocking_date','closed_at','culture_origin_date',
   'effective_start_date','batch_month','check_tray_count','hatchery_name','registration_kind',
   'previous_feed_kg','previous_feed_through'];
 when 'pond_seed_stockings' then
  category:='Stocking'; product:=r->>'supplier_name';
  q:=coalesce((r->>'purchased_pl')::numeric,0)+coalesce((r->>'bonus_pl')::numeric,0);
  unit:='PL'; record_day:=r->>'stocking_date';
  fields:=array['source_kind','supplier_name','purchased_pl','bonus_pl'];
 when 'pond_feed_entries' then
  category:='Feed'; q:=(r->>'quantity_kg')::numeric; unit:='kg'; record_day:=r->>'feed_date';
  select coalesce(nullif(btrim(brand||' '||product_name),''),'Feed') into product
   from public.feed_products where id=(r->>'feed_product_id')::uuid;
  fields:=array['session_number','session_label'];
 when 'pond_feed_day_details' then
  category:='Feed details'; product:='Daily feeding details'; record_day:=r->>'feed_date';
  fields:=array['feeding_time','fasting','notes'];
 when 'pond_application_entries' then
  select * into stock from public.inventory_products where id=(r->>'inventory_product_id')::uuid;
  category:=coalesce(nullif(r->>'preparation_category_snapshot',''),stock.category,'Applications');
  product:=coalesce(nullif(r->>'display_name_snapshot',''),stock.name,category);
  q:=(r->>'quantity')::numeric; unit:=r->>'unit';
  record_day:=coalesce(r->>'treatment_date',left(r->>'application_date',10));
  fields:=array['notes'];
 when 'count_samples' then
  category:='Sampling'; product:='Shrimp count'; record_day:=r->>'sample_date';
  fields:=array['count_value','sample_weight','sample_quantity','notes'];
 when 'pond_tray_checks' then
  category:='Tray check'; product:='Check tray'; record_day:=coalesce(r->>'feeding_date',left(r->>'feeding_at',10));
  fields:=array['feeding_at','checking_at','readings','feed_number','check_after_minutes'];
 when 'pond_water_reports' then
  category:='Water report'; product:='Water report'; record_day:=r->>'report_date';
  fields:=array['ph','ph_morning','ph_evening','dissolved_oxygen','salinity','temperature','notes',
   'total_alkalinity','bicarbonates','calcium','magnesium','total_hardness','potassium','total_ammonia',
   'nitrates','total_green_colonies','total_yellow_colonies','sodium','ionised_ammonia',
   'un_ionised_ammonia','nitrites','ammonia_basis','nitrite_basis','chloride','shrimp_distress','carbonates'];
 when 'pond_vibrio_reports' then
  category:='Microbiology'; product:='Microbiology report'; record_day:=r->>'report_date';
  fields:=array['yellow_colonies','green_colonies','total_vibrio_count','total_bacteria_count','notes'];
 when 'pond_harvest_records' then
  category:='Harvest'; product:=case when (r->>'is_partial')::boolean then 'Partial harvest' else 'Final harvest' end;
  q:=(r->>'weight_kg')::numeric; unit:='kg'; record_day:=r->>'harvest_date';
  fields:=array['is_partial','count_per_kg','notes','price_per_kg','total_price','buyer_name'];
 when 'manual_expenses' then
  category:=case when r->>'category' in ('PL','PL purchase') then 'PL Cost'
   when lower(coalesce(r->>'category','')) like '%transport%' then 'Transportation'
   else 'Other Expenses' end;
  product:=coalesce(nullif(r->>'daily_input_type',''),nullif(r->>'category',''),'Expense');
  record_day:=r->>'expense_date'; fields:=array['description','amount','currency'];
 when 'pond_nursery_transfers' then
  category:='Nursery shift'; product:='Nursery shift';
  q:=(r->>'pl_shifted')::numeric; unit:='PL'; record_day:=r->>'shift_date';
  fields:=array['shifted_weight_kg','shrimp_size_value','shrimp_size_unit'];
 else return null;
 end case;
 select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into v
  from jsonb_each(r) where key=any(fields);
 -- Canonical empty strings stop retries or whitespace-only notes producing edits.
 for k in select key from jsonb_each(v) where jsonb_typeof(value)='string' loop
  v:=jsonb_set(v,array[k],coalesce(to_jsonb(nullif(btrim(v->>k),'')),'null'::jsonb));
 end loop;
 return jsonb_strip_nulls(v||jsonb_build_object('category',category,
  'product',coalesce(product,category),'quantity',q,'unit',unit,'record_date',record_day));
end $$;

create or replace function public.capture_pond_activity() returns trigger
language plpgsql security definer set search_path='' as $$
declare b jsonb; a jsonb; r jsonb; p public.ponds; src text; key text; actor text;
 old_event public.pond_activity_events; related uuid; related_name text; kind text;
begin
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

-- Derived metrics, inventory allocations, preparation containers, and growth
-- benchmarks are deliberately absent; their source operations are logged once.
do $$ declare t text; begin
 foreach t in array array['ponds','pond_crop_cycles','pond_seed_stockings','pond_feed_entries',
  'pond_feed_day_details','pond_application_entries','count_samples','pond_tray_checks',
  'pond_water_reports','pond_vibrio_reports','pond_harvest_records','manual_expenses','pond_nursery_transfers'] loop
  execute format('drop trigger if exists zzz_capture_pond_activity on public.%I',t);
  execute format('create trigger zzz_capture_pond_activity after insert or update or delete on public.%I for each row execute function public.capture_pond_activity()',t);
 end loop;
end $$;

create or replace function public.visible_pond_activity_value(v jsonb,prices boolean,see_source boolean,see_destination boolean,destination text)
returns jsonb language sql immutable set search_path='' as $$
 select case when v is null then null else
  (case when prices then v else v-array['amount','currency','price_per_kg','total_price','buyer_name'] end)
  -case when see_source then array[]::text[] else array['source_pond'] end
  -case when see_destination then array[]::text[] else array['destination_pond'] end
  ||case when see_source then '{}'::jsonb else jsonb_build_object('pond_name',destination) end end
$$;

create or replace function public.get_pond_activity(
 p_farm uuid,p_before_at timestamptz default null,p_before_key text default null,p_limit integer default 61
) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb; tz text; owner boolean;
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted.' using errcode='42501'; end if;
 select timezone,owner_user_id=auth.uid() into tz,owner from public.farms where id=p_farm and archived_at is null;
 if not found then raise exception 'This farm has been reset. Reopen Ponds.' using errcode='22023'; end if;
 if (p_before_at is null)<>(p_before_key is null) then raise exception 'Reopen Pond Activity to load its history.' using errcode='22023'; end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.occurred_at desc,x.event_key desc),'[]'::jsonb) into result from (
  select e.event_key,e.activity_type,e.category,e.occurred_at,e.actor_name,
   case when access.source then e.pond_name else e.related_pond_name end pond_name,
   public.visible_pond_activity_value(e.before_value,access.prices,access.source,access.destination,e.related_pond_name) before_value,
   public.visible_pond_activity_value(e.after_value,access.prices,access.source,access.destination,e.related_pond_name) after_value,
   to_char(e.occurred_at at time zone tz,'YYYY-MM-DD') activity_date,
   to_char(e.occurred_at at time zone tz,'HH24:MI') activity_time
  from public.pond_activity_events e
  cross join lateral (select owner or public.can_access_pond(e.pond_id) source,
   e.related_pond_id is not null and (owner or public.can_access_pond(e.related_pond_id)) destination,
   owner or public.can_view_pond_financials(e.pond_id) prices) access
  where e.farm_id=p_farm and (access.source or access.destination)
   and (not e.financial_only or access.prices)
   and (p_before_at is null or (e.occurred_at,e.event_key)<(p_before_at,p_before_key))
  order by e.occurred_at desc,e.event_key desc limit greatest(1,least(coalesce(p_limit,61),101))
 ) x;
 return result;
end $$;
revoke all on function public.pond_activity_value(text,jsonb),public.capture_pond_activity(),
 public.visible_pond_activity_value(jsonb,boolean,boolean,boolean,text) from public,anon,authenticated;
revoke all on function public.get_pond_activity(uuid,timestamptz,text,integer) from public,anon;
grant execute on function public.get_pond_activity(uuid,timestamptz,text,integer) to authenticated;
notify pgrst,'reload schema';
commit;
select 'Pond Activity is ready. New pond changes will be recorded.' as result;
