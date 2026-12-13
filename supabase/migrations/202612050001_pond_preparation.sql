-- Optional preparation periods belong to a physical pond until actual stocking.
-- Existing record IDs, FIFO allocations and historical category/cost snapshots
-- survive attachment to the next crop. No placeholder crop or PL is created.
begin;

create table if not exists public.pond_preparations (
  id uuid primary key default gen_random_uuid(),
  pond_id uuid not null references public.ponds(id) on delete cascade,
  crop_id uuid unique references public.pond_crop_cycles(id) on delete cascade,
  first_record_date date not null,
  created_at timestamptz not null default clock_timestamp(),
  created_by uuid not null references public.profiles(id)
);
create unique index if not exists pond_preparations_one_pending
  on public.pond_preparations(pond_id) where crop_id is null;
alter table public.pond_preparations enable row level security;
revoke all on public.pond_preparations from anon,authenticated;
grant select on public.pond_preparations to authenticated;
drop policy if exists preparation_read on public.pond_preparations;
create policy preparation_read on public.pond_preparations for select to authenticated
  using(public.can_access_pond(pond_id));

do $$ declare t text; begin
  foreach t in array array['pond_application_entries','manual_expenses',
      'pond_water_reports','pond_vibrio_reports','inventory_usage'] loop
    execute format('alter table public.%I add column if not exists preparation_id uuid references public.pond_preparations(id)',t);
    execute format('create index if not exists %I on public.%I(preparation_id) where preparation_id is not null',t||'_preparation_idx',t);
  end loop;
end $$;
alter table public.pond_application_entries add column if not exists preparation_category_snapshot text;
alter table public.inventory_usage alter column crop_id drop not null;
alter table public.pond_water_reports alter column crop_id drop not null;
alter table public.pond_vibrio_reports alter column crop_id drop not null;
alter table public.pond_water_reports alter column days_of_culture drop not null;
alter table public.pond_water_reports drop constraint if exists water_full_panel_required;
alter table public.pond_water_reports add constraint water_full_panel_required check (
  total_alkalinity is not null and bicarbonates is not null and calcium is not null
  and magnesium is not null and total_hardness is not null
  and (days_of_culture is not null or preparation_id is not null)
  and (carbonates is not null or (ionised_ammonia is not null
    and pond_area_acres is not null and water_depth_feet is not null))
) not valid;

create or replace function public.pond_preparation_first_date(p_pond uuid,p_crop uuid default null)
returns date language sql stable security definer set search_path='' as $$
  select coalesce(max((c.closed_at at time zone f.timezone)::date),date '2000-01-01')
  from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id
    join public.farms f on f.id=p.farm_id
  where c.pond_id=p_pond and c.closed_at is not null and c.id is distinct from p_crop
$$;

create or replace function public.ensure_pond_preparation(p_pond uuid,p_crop uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_id uuid;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Pond access not granted' using errcode='42501'; end if;
  perform 1 from public.ponds where id=p_pond for update;
  if p_crop is not null and not exists(select 1 from public.pond_crop_cycles
    where id=p_crop and pond_id=p_pond and closed_at is null) then
    raise exception 'This pond cycle changed. Reload before saving.' using errcode='40001'; end if;
  select id into v_id from public.pond_preparations
    where pond_id=p_pond and crop_id is not distinct from p_crop;
  if v_id is null then
    insert into public.pond_preparations(pond_id,crop_id,first_record_date,created_by)
    values(p_pond,p_crop,public.pond_preparation_first_date(p_pond,p_crop),auth.uid())
    returning id into v_id;
  end if;
  return v_id;
end $$;

create or replace function public.pond_preparation_record_allowed(
  p_pond uuid,p_preparation uuid,p_crop uuid,p_date date)
returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from public.pond_preparations s
    join public.ponds p on p.id=s.pond_id join public.farms f on f.id=p.farm_id
    where s.id=p_preparation and s.pond_id=p_pond
      and s.crop_id is not distinct from p_crop and p_date>=s.first_record_date
      and p_date<=(now() at time zone f.timezone)::date
      and (case when p_crop is null then not exists(select 1 from public.pond_crop_cycles c
        where c.pond_id=p.id and c.closed_at is null)
        else exists(select 1 from public.pond_crop_cycles c where c.id=p_crop
          and c.pond_id=p.id and c.closed_at is null) end))
$$;

-- This runs before existing validators. A record, rather than opening a page,
-- creates a preparation period. A failed save rolls the period back as well.
create or replace function public.set_pond_preparation_record_context() returns trigger
language plpgsql security definer set search_path='' as $$
declare p public.ponds; c public.pond_crop_cycles; day date; sid uuid; cid uuid;
  previous jsonb; row_data jsonb; tz text; today date;
begin
  if coalesce(current_setting('aqualedger.preparation_bind',true),'')='yes'
    or coalesce(current_setting('aqualedger.store_entry_reprice',true),'')='yes' then return new; end if;
  row_data:=to_jsonb(new);
  if tg_table_name='manual_expenses' and row_data->>'daily_input_type' is null then return new; end if;
  select * into p from public.ponds where id=new.pond_id for update;
  select f.timezone,(now() at time zone f.timezone)::date into tz,today from public.farms f where f.id=p.farm_id;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if tg_op='UPDATE' then previous:=to_jsonb(old); end if;
  day:=coalesce(nullif(row_data->>'treatment_date','')::date,
    nullif(row_data->>'expense_date','')::date,nullif(row_data->>'report_date','')::date,
    (nullif(row_data->>'application_date','')::timestamptz at time zone tz)::date);
  if previous->>'preparation_id' is null and c.id is not null and day>=c.stocking_date and new.preparation_id is null then return new; end if;
  if not public.can_write_pond(new.pond_id) then raise exception 'Pond access not granted' using errcode='42501'; end if;
  if day is null or day>today then raise exception 'Choose a record date up to today' using errcode='22023'; end if;
  if previous->>'preparation_id' is not null then
    sid:=(previous->>'preparation_id')::uuid;
    select crop_id into cid from public.pond_preparations where id=sid and pond_id=p.id;
    if cid is distinct from c.id or not public.pond_preparation_record_allowed(p.id,sid,cid,day) then
      raise exception 'This preparation belongs to a previous pond cycle' using errcode='22023'; end if;
  elsif c.id is null or day<c.stocking_date then
    if tg_op='UPDATE' and exists(select 1 from public.pond_cycle_record_links
      where source_table=tg_table_name and record_id=row_data->>'id' and crop_id is distinct from c.id) then
      raise exception 'This record belongs to a previous pond cycle' using errcode='22023'; end if;
    cid:=c.id; sid:=public.ensure_pond_preparation(p.id,cid);
    if not public.pond_preparation_record_allowed(p.id,sid,cid,day) then
      raise exception 'Choose a preparation date after the previous cycle ended, up to today' using errcode='22023'; end if;
  else
    if new.preparation_id is not null then
      raise exception 'Preparation identity is assigned by the record service' using errcode='22023'; end if;
    return new;
  end if;
  new.preparation_id:=sid;
  if tg_table_name='pond_application_entries' and (tg_op='INSERT' or
      row_data->>'inventory_product_id' is distinct from previous->>'inventory_product_id' or
      row_data->>'preparation_category_snapshot' is null) then
    new.preparation_category_snapshot:=public.pond_cycle_application_category(
      nullif(row_data->>'inventory_product_id','')::uuid,p.id);
  end if;
  if tg_table_name<>'pond_application_entries' then new.crop_id:=cid; end if;
  return new;
end $$;
do $$ declare t text; begin
  foreach t in array array['pond_application_entries','manual_expenses','pond_water_reports','pond_vibrio_reports'] loop
    execute format('drop trigger if exists a00_pond_preparation_context on public.%I',t);
    execute format('create trigger a00_pond_preparation_context before insert or update on public.%I for each row execute function public.set_pond_preparation_record_context()',t);
  end loop;
end $$;

create or replace function public.bind_pond_preparation_to_crop() returns trigger
language plpgsql security definer set search_path='' as $$
declare sid uuid; bind_setting text; inventory_setting text; inline_setting text;
begin
  select id into sid from public.pond_preparations where pond_id=new.pond_id and crop_id is null for update;
  bind_setting:=coalesce(current_setting('aqualedger.preparation_bind',true),'');
  inventory_setting:=coalesce(current_setting('aqualedger.inventory_write',true),'');
  inline_setting:=coalesce(current_setting('aqualedger.inline_record_write',true),'');
  perform set_config('aqualedger.preparation_bind','yes',true);
  perform set_config('aqualedger.inventory_write','yes',true);
  perform set_config('aqualedger.inline_record_write','yes',true);
  if sid is not null then
    update public.pond_preparations set crop_id=new.id where id=sid;
    update public.manual_expenses set crop_id=new.id where preparation_id=sid;
    update public.pond_water_reports set crop_id=new.id where preparation_id=sid;
    update public.pond_vibrio_reports set crop_id=new.id where preparation_id=sid;
    update public.pond_application_entries set preparation_id=sid where preparation_id=sid;
    -- Only ownership changes. Existing quantities, lots and cost snapshots stay.
    update public.inventory_usage set crop_id=new.id where preparation_id=sid;
  end if;
  -- Stocking date edits also keep DOC absent before stocking. Classification in
  -- history is date-based, so same-day preparation becomes During cycle.
  update public.pond_water_reports set days_of_culture=case
    when report_date<new.stocking_date then null
    else report_date-coalesce(new.culture_origin_date,new.stocking_date) end
    where crop_id=new.id and preparation_id is not null;
  perform set_config('aqualedger.preparation_bind',bind_setting,true);
  perform set_config('aqualedger.inventory_write',inventory_setting,true);
  perform set_config('aqualedger.inline_record_write',inline_setting,true);
  return new;
end $$;
drop trigger if exists zz_bind_pond_preparation on public.pond_crop_cycles;
create trigger zz_bind_pond_preparation after insert or update of stocking_date on public.pond_crop_cycles
  for each row execute function public.bind_pond_preparation_to_crop();

create or replace function public.pond_preparation_summary(p_pond uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.pond_crop_cycles; s public.pond_preparations; records bigint; cost numeric;
begin
  if not public.can_access_pond(p_pond) then raise exception 'Pond access not granted' using errcode='42501'; end if;
  select x.* into c from public.pond_crop_cycles x join public.ponds p on p.id=x.pond_id
    where x.pond_id=p_pond and x.closed_at is null and p.status='ACTIVE'
      and p.stocking_date is not null and p.total_stocked_pl>0;
  select * into s from public.pond_preparations where pond_id=p_pond and crop_id is not distinct from c.id;
  select count(*),coalesce(sum(amount),0) into records,cost from (
    select amount from public.pond_application_entries where preparation_id=s.id
    union all select amount from public.manual_expenses where preparation_id=s.id
    union all select 0 from public.pond_water_reports where preparation_id=s.id
    union all select 0 from public.pond_vibrio_reports where preparation_id=s.id
  ) r;
  return jsonb_build_object('pond_id',p_pond,'current_crop_id',c.id,'stocking_date',c.stocking_date,
    'preparation_id',s.id,'preparation_first_date',coalesce(s.first_record_date,public.pond_preparation_first_date(p_pond,c.id)),
    'preparation_record_count',records,'can_write_records',public.can_write_pond(p_pond),'preparation_cost_rupees',case when public.can_view_pond_financials(p_pond) then cost else null end);
end $$;

create or replace function public.get_pond_preparation_summaries() returns jsonb
language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(public.pond_preparation_summary(p.id)),'[]'::jsonb)
  from public.ponds p where public.can_access_pond(p.id)
$$;

create or replace function public.get_pond_preparation_history(p_pond uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare context jsonb; sid uuid; financial boolean; apps jsonb; expenses jsonb; water jsonb; micro jsonb;
begin
  context:=public.pond_preparation_summary(p_pond); sid:=nullif(context->>'preparation_id','')::uuid;
  financial:=public.can_view_pond_financials(p_pond);
  select coalesce(jsonb_agg((case when financial then to_jsonb(e) else to_jsonb(e)-'amount' end)
    ||jsonb_build_object('category_snapshot',coalesce(l.category_snapshot,e.preparation_category_snapshot,public.pond_cycle_application_category(e.inventory_product_id,e.pond_id)))
    order by e.treatment_date desc,e.created_at),'[]'::jsonb) into apps
    from public.pond_application_entries e left join public.pond_cycle_record_links l
      on l.source_table='pond_application_entries' and l.record_id=e.id::text where e.preparation_id=sid;
  if financial then
    select coalesce(jsonb_agg(to_jsonb(e) order by e.expense_date desc,e.created_at),'[]'::jsonb)
      into expenses from public.manual_expenses e where e.preparation_id=sid;
  end if;
  select coalesce(jsonb_agg(to_jsonb(e) order by e.report_date desc),'[]'::jsonb)
    into water from public.pond_water_reports e where e.preparation_id=sid;
  select coalesce(jsonb_agg(to_jsonb(e) order by e.report_date desc),'[]'::jsonb)
    into micro from public.pond_vibrio_reports e where e.preparation_id=sid;
  return context||jsonb_build_object('can_view_financials',financial,'applications',apps,
    'expenses',coalesce(expenses,'[]'::jsonb),'water_reports',water,'microbiology_reports',micro);
end $$;

revoke all on function public.pond_preparation_first_date(uuid,uuid),public.ensure_pond_preparation(uuid,uuid),
  public.pond_preparation_record_allowed(uuid,uuid,uuid,date),public.set_pond_preparation_record_context(),
  public.bind_pond_preparation_to_crop(),public.pond_preparation_summary(uuid) from public,anon,authenticated;
revoke all on function public.get_pond_preparation_summaries(),public.get_pond_preparation_history(uuid) from public,anon;
grant execute on function public.get_pond_preparation_summaries(),public.get_pond_preparation_history(uuid) to authenticated;

-- Existing record writers/validators are extended below; their FIFO/revision,
-- access and currency validation remains intact.
create or replace function public.require_stocked_pond_operation() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_table_name='pond_application_entries' and nullif(to_jsonb(new)->>'preparation_id','') is not null
    and public.pond_preparation_record_allowed(new.pond_id,(to_jsonb(new)->>'preparation_id')::uuid,
      (select crop_id from public.pond_preparations where id=(to_jsonb(new)->>'preparation_id')::uuid),
      (to_jsonb(new)->>'treatment_date')::date) then return new; end if;
  perform 1 from public.ponds p where p.id=new.pond_id and p.status='ACTIVE'
    and p.stocking_date is not null and p.total_stocked_pl>0 for share;
  if not found then raise exception 'Start an active cycle before adding pond records' using errcode='23514'; end if;
  return new;
end $$;
revoke all on function public.require_stocked_pond_operation() from public,anon,authenticated;

CREATE OR REPLACE FUNCTION public.validate_quick_record()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds; c public.pond_crop_cycles; v_day date; v_today date; v_tz text;
begin
  if tg_table_name='pond_water_reports' and nullif(to_jsonb(new)->>'preparation_id','') is not null and public.pond_preparation_record_allowed(new.pond_id,(to_jsonb(new)->>'preparation_id')::uuid,(to_jsonb(new)->>'crop_id')::uuid,(to_jsonb(new)->>'report_date')::date) then return new; end if;
  select * into p from public.ponds where id=new.pond_id for share;
  if not found or not public.can_write_pond(p.id) or new.entered_by is distinct from auth.uid() then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if not found or p.status<>'ACTIVE' then raise exception 'Start a cycle before adding records'; end if;
  new.crop_id := c.id;
  select timezone into v_tz from public.farms where id=p.farm_id;
  v_today := (now() at time zone v_tz)::date;
  if tg_table_name='pond_tray_checks' then
    if cardinality(new.readings)<>p.check_tray_count or array_position(new.readings,null) is not null
        or array_ndims(new.readings) is distinct from 1 then
      raise exception 'Record exactly one result for every configured tray'; end if;
    if new.checking_at>now() then raise exception 'Checking time cannot be in the future'; end if;
    v_day := (new.feeding_at at time zone v_tz)::date;
  elsif tg_table_name='pond_water_reports' then v_day:=new.report_date;
  else v_day:=new.harvest_date;
  end if;
  if v_day<c.stocking_date or v_day>v_today then raise exception 'Choose a date during the active cycle'; end if;
  return new;
end $function$;

-- BEGIN EXTENDED EXISTING WRITERS

CREATE OR REPLACE FUNCTION public.save_pond_record_entries(p_pond uuid, p_feed boolean, p_entries jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pond public.ponds; item public.inventory_products; old_feed public.pond_feed_entries;
  old_treatment public.pond_application_entries;
  entry jsonb; entry_id uuid; item_id uuid; v_product uuid; entry_date date;
  qty numeric; num integer; name text; unit text; price numeric; amount numeric;
  today date; crop uuid; old_setting text; same boolean; saved_ids uuid[]:='{}';
  dates date[]:='{}'; u public.inventory_usage; target record; r record;
  target_qty numeric; cost numeric; cumulative numeric; allocated numeric;
  row_cost numeric; result jsonb;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into pond from public.ponds where id=p_pond for update;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=pond.farm_id;
  select id into crop from public.pond_crop_cycles where pond_id=pond.id and closed_at is null;
  if p_feed is null or pond.id is null or (p_feed and (pond.status is distinct from 'ACTIVE' or pond.stocking_date is null or coalesce(pond.total_stocked_pl,0)<=0 or crop is null)) then
    raise exception 'Start an active pond cycle first' using errcode='22023';
  end if;
  if p_entries is null or jsonb_typeof(p_entries)<>'array' then raise exception 'Provide record entries' using errcode='22023'; end if;
  if jsonb_array_length(p_entries) not between 1 and 100 then raise exception 'Save between 1 and 100 entries at a time' using errcode='22023'; end if;
  if (select count(distinct e->>'id') from jsonb_array_elements(p_entries) e)<>jsonb_array_length(p_entries) then raise exception 'Duplicate entry IDs' using errcode='22023'; end if;
  if p_feed and (select count(distinct (e->>'date',e->>'session')) from jsonb_array_elements(p_entries) e)<>jsonb_array_length(p_entries) then raise exception 'Duplicate feedings' using errcode='22023'; end if;

  -- Every Store writer locks products before receipt lots. Lock all old/new
  -- products in a stable order, including legacy day allocations and corrections.
  perform 1 from public.inventory_products ip where ip.id in (
    select nullif(e->>'inventory_product_id','')::uuid from jsonb_array_elements(p_entries) e
    union select iu.product_id from public.inventory_usage iu where iu.pond_id=pond.id and (
      (p_feed and iu.source='Feed' and iu.activity_date in (select (e->>'date')::date from jsonb_array_elements(p_entries) e)) or
      (not p_feed and iu.source_key in (select 'treatment:'||(e->>'id') from jsonb_array_elements(p_entries) e)))) order by ip.id for update;
  old_setting:=coalesce(current_setting('aqualedger.inventory_write',true),'');
  perform set_config('aqualedger.inventory_write','yes',true);
  perform set_config('aqualedger.inline_record_write','yes',true);

  for entry in select value from jsonb_array_elements(p_entries) loop
    entry_id:=(entry->>'id')::uuid; entry_date:=(entry->>'date')::date;
    qty:=(entry->>'quantity')::numeric; num:=(entry->>'session')::integer;
    item_id:=nullif(entry->>'inventory_product_id','')::uuid;
    v_product:=nullif(entry->>'feed_product_id','')::uuid;
    name:=btrim(entry->>'name'); unit:=''; price:=null; amount:=null;
    item.id:=null;
    if entry_id is null or entry_date is null or entry_date<(case when p_feed then pond.stocking_date else public.pond_preparation_first_date(pond.id,crop) end) or entry_date>today
      or qty is null or qty<=0 or qty>999999999 or qty<>round(qty,3)
      or length(coalesce(name,'')) not between 1 and 120 or (p_feed and (num is null or num<1)) then
      raise exception 'Choose a cycle date, product and positive quantity with up to 3 decimal places' using errcode='22023';
    end if;
    if item_id is null then
      raise exception 'Select a product from this farm Store' using errcode='22023';
    end if;
    if item_id is not null then
      select * into item from public.inventory_products where id=item_id and farm_id=pond.farm_id and (case when p_feed then category='Feed' else category<>'Feed' end);
      if item.id is null then raise exception 'Select a product from this farm Store' using errcode='22023'; end if;
      name:=item.name; unit:=item.unit;
    end if;
    if p_feed then
      select * into old_feed from public.pond_feed_entries where id=entry_id;
      if old_feed.id is not null and (old_feed.pond_id<>pond.id or old_feed.feed_date<>entry_date or old_feed.session_number<>num) then
        raise exception 'This feeding belongs to another pond or date' using errcode='22023';
      end if;
      if exists(select 1 from public.pond_feed_entries where pond_id=pond.id and feed_date=entry_date and session_number=num and id<>entry_id) then
        raise exception 'Another feeding was added. Reload this date before saving.' using errcode='40001';
      end if;
      v_product:=item.feed_product_id;
      same:=old_feed.id is not null and old_feed.quantity_kg=qty and old_feed.inventory_product_id is not distinct from item_id and old_feed.feed_product_id=v_product;
      if old_feed.id is not null and nullif(entry->>'expected_revision','')::timestamptz is distinct from old_feed.updated_at and not same then
        raise exception 'This entry changed elsewhere. Reload before editing it.' using errcode='40001';
      end if;
      insert into public.pond_feed_entries(id,pond_id,feed_date,session_number,session_label,feed_product_id,quantity_kg,unit_price_snapshot,cost_snapshot,inventory_product_id,entered_by)
      values(entry_id,pond.id,entry_date,num,coalesce(nullif(entry->>'session_label',''),'Feed '||num),v_product,qty,price,round(qty*price,2),item_id,auth.uid())
      on conflict(id) do update set feed_product_id=excluded.feed_product_id,quantity_kg=excluded.quantity_kg,unit_price_snapshot=excluded.unit_price_snapshot,
        cost_snapshot=excluded.cost_snapshot,inventory_product_id=excluded.inventory_product_id,entered_by=auth.uid(),updated_at=clock_timestamp();
      update public.pond_feed_day_details set fasting=false,entered_by=auth.uid() where pond_id=pond.id and feed_date=entry_date and fasting;
      dates:=array_append(dates,entry_date);
    else
      select * into old_treatment from public.pond_application_entries where id=entry_id;
      if old_treatment.id is not null and (old_treatment.pond_id<>pond.id or exists(select 1 from public.pond_cycle_record_links l where l.source_table='pond_application_entries' and l.record_id=old_treatment.id::text and l.crop_id is distinct from crop) or (old_treatment.preparation_id is not null and not public.pond_preparation_record_allowed(pond.id,old_treatment.preparation_id,crop,entry_date))) then
        raise exception 'This treatment belongs to another pond cycle' using errcode='22023';
      end if;
      same:=old_treatment.id is not null and old_treatment.quantity=qty and old_treatment.inventory_product_id is not distinct from item_id and old_treatment.treatment_date=entry_date and old_treatment.display_name_snapshot=name;
      if old_treatment.id is not null and nullif(entry->>'expected_revision','')::timestamptz is distinct from old_treatment.updated_at and not same then
        raise exception 'This entry changed elsewhere. Reload before editing it.' using errcode='40001';
      end if;
      insert into public.pond_application_entries(id,pond_id,application_date,treatment_date,display_name_snapshot,quantity,unit,amount,product_type,inventory_product_id,entered_by)
      values(entry_id,pond.id,coalesce(old_treatment.application_date,now()),entry_date,name,qty,coalesce(unit,''),amount,null,item_id,auth.uid())
      on conflict(id) do update set treatment_date=excluded.treatment_date,display_name_snapshot=excluded.display_name_snapshot,quantity=excluded.quantity,
        unit=excluded.unit,amount=excluded.amount,product_type=null,inventory_product_id=excluded.inventory_product_id,entered_by=auth.uid(),updated_at=clock_timestamp();
    end if;
    saved_ids:=array_append(saved_ids,entry_id);
  end loop;

  if p_feed then
    -- Adopt the previous single-product daily ledger without releasing lots.
    update public.inventory_usage set source_key=source_key||':'||product_id where pond_id=pond.id and source='Feed' and activity_date=any(dates) and source_key='feed:'||pond.id||':'||activity_date;
  end if;
  -- Return reductions first. A product change can then use the returned stock
  -- in another entry in this same batch.
  for u in select * from public.inventory_usage where pond_id=pond.id and (
      (p_feed and source='Feed' and activity_date=any(dates)) or (not p_feed and source_key=any(select 'treatment:'||id from unnest(saved_ids) id))) order by product_id,source_key for update loop
    if p_feed then
      select coalesce(sum(quantity_kg),0) into target_qty from public.pond_feed_entries where pond_id=pond.id and feed_date=u.activity_date and inventory_product_id=u.product_id;
    else
      select coalesce(sum(quantity),0) into target_qty from public.pond_application_entries where 'treatment:'||id=u.source_key and inventory_product_id=u.product_id;
    end if;
    if target_qty<u.quantity then perform public.resize_inventory_usage(u.id,target_qty); end if;
    if target_qty=0 then delete from public.inventory_usage where id=u.id; end if;
  end loop;
  for target in
    select 'feed:'||pond.id||':'||feed_date||':'||inventory_product_id as key,inventory_product_id as product_id,feed_date as date,sum(quantity_kg) as quantity
      from public.pond_feed_entries where p_feed and pond_id=pond.id and feed_date=any(dates) and inventory_product_id is not null group by feed_date,inventory_product_id
    union all
    select 'treatment:'||id,inventory_product_id,treatment_date,quantity from public.pond_application_entries where not p_feed and id=any(saved_ids) and inventory_product_id is not null
    order by product_id,key
  loop
    select * into u from public.inventory_usage where source_key=target.key;
    if u.id is null then
      insert into public.inventory_usage(product_id,pond_id,crop_id,preparation_id,activity_date,source,source_key,entered_by) values(target.product_id,pond.id,crop,(select a.preparation_id from public.pond_application_entries a where 'treatment:'||a.id=target.key),target.date,case when p_feed then 'Feed' else 'Treatment' end,target.key,auth.uid()) returning * into u;
    end if;
    update public.inventory_usage set activity_date=target.date where id=u.id;
    cost:=public.resize_inventory_usage(u.id,target.quantity);
    if p_feed then
      cumulative:=0;allocated:=0;
      for r in select * from public.pond_feed_entries where pond_id=pond.id and feed_date=target.date and inventory_product_id=target.product_id order by session_number loop
        cumulative:=cumulative+r.quantity_kg;row_cost:=round(cost*cumulative/target.quantity,2)-allocated;allocated:=allocated+row_cost;
        update public.pond_feed_entries set cost_snapshot=row_cost,unit_price_snapshot=round(cost/target.quantity,2) where id=r.id;
      end loop;
    else
      update public.pond_application_entries set amount=cost where 'treatment:'||id=target.key;
    end if;
  end loop;
  for entry_id in select unnest(saved_ids) loop
    insert into public.audit_logs(actor_user_id,action,entity_type,entity_id) values(auth.uid(),'RECORD_SAVED',case when p_feed then 'pond_feed_entry' else 'pond_application_entry' end,entry_id);
  end loop;
  if p_feed then
    select jsonb_agg(jsonb_build_object('id',e.id,'date',e.feed_date,'session',e.session_number,'session_label',e.session_label,'name',coalesce(ip.name,concat_ws(' · ',nullif(f.brand,''),f.product_name)),
      'quantity',e.quantity_kg,'unit','kg','feed_product_id',e.feed_product_id,'inventory_product_id',e.inventory_product_id,'revision',e.updated_at) order by e.session_number)
      into result from public.pond_feed_entries e join public.feed_products f on f.id=e.feed_product_id left join public.inventory_products ip on ip.id=e.inventory_product_id where e.id=any(saved_ids);
  else
    select jsonb_agg(jsonb_build_object('id',e.id,'date',e.treatment_date,'name',e.display_name_snapshot,'quantity',e.quantity,'unit',e.unit,'inventory_product_id',e.inventory_product_id,'revision',e.updated_at) order by e.treatment_date,e.created_at)
      into result from public.pond_application_entries e where e.id=any(saved_ids);
  end if;
  perform set_config('aqualedger.inventory_write',old_setting,true);
  perform set_config('aqualedger.inline_record_write','',true);
  return coalesce(result,'[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.delete_pond_record_entry(p_pond uuid, p_feed boolean, p_entry uuid, p_expected_revision timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pond public.ponds; old_feed public.pond_feed_entries; old_treatment public.pond_application_entries;
  day date; revision timestamptz; u public.inventory_usage; qty numeric;
  r record; cumulative numeric; allocated numeric; row_cost numeric; cost numeric;
  inventory_setting text; inline_setting text;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into pond from public.ponds where id=p_pond for update;
  if p_feed is null or p_entry is null or pond.id is null or (p_feed and (pond.status is distinct from 'ACTIVE'
    or pond.stocking_date is null or not exists(select 1 from public.pond_crop_cycles where pond_id=pond.id and closed_at is null))) then
    raise exception 'Start an active pond cycle first' using errcode='22023'; end if;
  if p_feed then
    select * into old_feed from public.pond_feed_entries where id=p_entry;
    if not found then return; end if;
    if old_feed.pond_id<>pond.id then raise exception 'Entry belongs to another pond' using errcode='42501'; end if;
    day:=old_feed.feed_date; revision:=old_feed.updated_at;
  else
    select * into old_treatment from public.pond_application_entries where id=p_entry;
    if not found then return; end if;
    if old_treatment.pond_id<>pond.id then raise exception 'Entry belongs to another pond' using errcode='42501'; end if;
    day:=coalesce(old_treatment.treatment_date,(old_treatment.application_date at time zone 'Asia/Kolkata')::date); revision:=old_treatment.updated_at;
  end if;
  if (p_feed and day<pond.stocking_date) or (not p_feed and (exists(select 1 from public.pond_cycle_record_links l where l.source_table='pond_application_entries' and l.record_id=p_entry::text and l.crop_id is distinct from (select id from public.pond_crop_cycles where pond_id=pond.id and closed_at is null)) or (old_treatment.preparation_id is not null and not public.pond_preparation_record_allowed(pond.id,old_treatment.preparation_id,(select id from public.pond_crop_cycles where pond_id=pond.id and closed_at is null),day)))) then raise exception 'Entry belongs to a previous pond cycle' using errcode='22023'; end if;
  if p_expected_revision is null or revision is distinct from p_expected_revision then
    raise exception 'This entry changed elsewhere. Reload before deleting it.' using errcode='40001'; end if;
  -- Same lock order as Save and other Store writers: pond, products, usage/lots.
  perform 1 from public.inventory_products ip where ip.id in (
    select product_id from public.inventory_usage where pond_id=pond.id and (
      (p_feed and source='Feed' and activity_date=day) or (not p_feed and source_key='treatment:'||p_entry))) order by ip.id for update;
  inventory_setting:=coalesce(current_setting('aqualedger.inventory_write',true),'');
  inline_setting:=coalesce(current_setting('aqualedger.inline_record_write',true),'');
  perform set_config('aqualedger.inventory_write','yes',true);
  perform set_config('aqualedger.inline_record_write','yes',true);
  if p_feed then
    delete from public.pond_feed_entries where id=p_entry;
    update public.inventory_usage set source_key=source_key||':'||product_id where pond_id=pond.id and source='Feed' and activity_date=day and source_key='feed:'||pond.id||':'||day;
  else delete from public.pond_application_entries where id=p_entry;
  end if;
  for u in select * from public.inventory_usage where pond_id=pond.id and (
    (p_feed and source='Feed' and activity_date=day) or (not p_feed and source_key='treatment:'||p_entry)) order by product_id,source_key for update loop
    if p_feed then
      select coalesce(sum(quantity_kg),0) into qty from public.pond_feed_entries where pond_id=pond.id and feed_date=day and inventory_product_id=u.product_id;
    else qty:=0; end if;
    cost:=public.resize_inventory_usage(u.id,qty);
    if qty=0 then delete from public.inventory_usage where id=u.id;
    elsif p_feed then
      cumulative:=0;allocated:=0;
      for r in select * from public.pond_feed_entries where pond_id=pond.id and feed_date=day and inventory_product_id=u.product_id order by session_number loop
        cumulative:=cumulative+r.quantity_kg; row_cost:=round(cost*cumulative/qty,2)-allocated; allocated:=allocated+row_cost;
        update public.pond_feed_entries set cost_snapshot=row_cost,unit_price_snapshot=round(cost/qty,2) where id=r.id;
      end loop;
    end if;
  end loop;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id) values(auth.uid(),'RECORD_DELETED',case when p_feed then 'pond_feed_entry' else 'pond_application_entry' end,p_entry);
  perform set_config('aqualedger.inventory_write',inventory_setting,true);
  perform set_config('aqualedger.inline_record_write',inline_setting,true);
end $function$;

CREATE OR REPLACE FUNCTION public.capture_pond_cycle_record_link()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_row jsonb; v_key text; v_crop uuid; v_pond uuid; v_day date; v_timezone text;
begin
  v_row:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
  if tg_op<>'DELETE' and nullif(v_row->>'preparation_id','') is not null and exists(select 1 from public.pond_preparations where id=(v_row->>'preparation_id')::uuid and crop_id is null) then return new; end if;
  v_key:=coalesce(v_row->>'id',(v_row->>'pond_id')||':'||(v_row->>'feed_date'));
  if tg_op='DELETE' then
    delete from public.pond_cycle_record_links where source_table=tg_table_name and record_id=v_key;
    return old;
  end if;
  if exists(select 1 from public.pond_cycle_record_links where source_table=tg_table_name and record_id=v_key) then
    if tg_table_name='pond_feed_entries' and tg_op='UPDATE' and
      ((to_jsonb(old)->>'feed_product_id') is distinct from (v_row->>'feed_product_id') or
       (to_jsonb(old)->>'inventory_product_id') is distinct from (v_row->>'inventory_product_id')) then
      update public.pond_cycle_record_links
      set display_name_snapshot=public.pond_cycle_feed_display_name(
        nullif(v_row->>'feed_product_id','')::uuid,nullif(v_row->>'inventory_product_id','')::uuid)
      where source_table=tg_table_name and record_id=v_key;
    end if;
    if tg_table_name='pond_application_entries' and tg_op='UPDATE' and
      (to_jsonb(old)->>'inventory_product_id') is distinct from (v_row->>'inventory_product_id') then
      update public.pond_cycle_record_links
      set category_snapshot=public.pond_cycle_application_category(
        nullif(v_row->>'inventory_product_id','')::uuid,(v_row->>'pond_id')::uuid),
        category_snapshot_captured=true
      where source_table=tg_table_name and record_id=v_key;
    end if;
    return new;
  end if;
  v_pond:=(v_row->>'pond_id')::uuid;
  v_crop:=coalesce(nullif(v_row->>'crop_id','')::uuid,(select crop_id from public.pond_preparations where id=nullif(v_row->>'preparation_id','')::uuid));
  if v_crop is null and tg_op='INSERT' then
    select id into v_crop from public.pond_crop_cycles where pond_id=v_pond and closed_at is null;
  end if;
  if v_crop is null then
    select f.timezone into v_timezone from public.ponds p join public.farms f on f.id=p.farm_id where p.id=v_pond;
    v_day:=coalesce(nullif(v_row->>'feed_date','')::date,nullif(v_row->>'treatment_date','')::date,
      nullif(v_row->>'sample_date','')::date,nullif(v_row->>'expense_date','')::date,
      nullif(v_row->>'harvest_date','')::date,(nullif(v_row->>'application_date','')::timestamptz at time zone v_timezone)::date);
    v_crop:=public.resolve_legacy_pond_record_crop(v_pond,v_day,nullif(v_row->>'created_at','')::timestamptz,tg_table_name='manual_expenses');
  end if;
  if v_crop is not null then
    insert into public.pond_cycle_record_links(source_table,record_id,crop_id,display_name_snapshot,category_snapshot,category_snapshot_captured)
    values(tg_table_name,v_key,v_crop,case when tg_table_name='pond_feed_entries' then
      public.pond_cycle_feed_display_name(nullif(v_row->>'feed_product_id','')::uuid,
        nullif(v_row->>'inventory_product_id','')::uuid) end,
      case when tg_table_name='pond_application_entries' then
        coalesce(v_row->>'preparation_category_snapshot', public.pond_cycle_application_category(nullif(v_row->>'inventory_product_id','')::uuid,v_pond)) end,
      tg_table_name='pond_application_entries')
      on conflict(source_table,record_id) do nothing;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.protect_pond_cycle_history_record()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_old jsonb;v_new jsonb;v_key text;v_crop uuid;
begin
 if coalesce(current_setting('aqualedger.preparation_bind',true),'')='yes' then return new; end if;
 v_old:=to_jsonb(old); v_new:=case when tg_op='UPDATE' then to_jsonb(new) else v_old end;
 v_key:=coalesce(v_old->>'id',(v_old->>'pond_id')||':'||(v_old->>'feed_date'));
 v_crop:=nullif(v_old->>'crop_id','')::uuid;
 if v_crop is null then select crop_id into v_crop from public.pond_cycle_record_links where source_table=tg_table_name and record_id=v_key; end if;
 if tg_op='UPDATE' and ((v_new->>'pond_id') is distinct from (v_old->>'pond_id')
    or coalesce(v_new->>'id',(v_new->>'pond_id')||':'||(v_new->>'feed_date')) is distinct from v_key
    or (nullif(v_new->>'crop_id','') is not null and nullif(v_new->>'crop_id','')::uuid is distinct from v_crop)) then
   raise exception 'History records cannot move to another pond or cycle' using errcode='22023';
 end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION public.validate_daily_other_expense()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds; c public.pond_crop_cycles; today date; day date;
begin
  if tg_op='DELETE' and public.farm_reset_deleting(to_jsonb(old)) then return old; end if;
  if coalesce(current_setting('aqualedger.preparation_bind',true),'')='yes' then return new; end if;
  if tg_op='DELETE' then
    if old.daily_input_type is null then return old; end if;
  elsif new.daily_input_type is null then
    if tg_op='UPDATE' and old.daily_input_type is not null then
      raise exception 'The expense source cannot be changed' using errcode='22023';
    end if;
    return new;
  end if;
  if not public.can_write_pond(coalesce(new.pond_id,old.pond_id))
    or not public.can_view_pond_financials(coalesce(new.pond_id,old.pond_id)) then
    raise exception 'You do not have permission to manage these expenses' using errcode='42501';
  end if;
  select * into p from public.ponds where id=coalesce(new.pond_id,old.pond_id) for update;
  select * into c from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if (p.status is distinct from 'ACTIVE' or c.id is null) and coalesce(new.preparation_id,old.preparation_id) is null then
    raise exception 'Expenses can only be changed in a running cycle' using errcode='22023';
  end if;
  if tg_op<>'INSERT' and (old.crop_id is distinct from c.id or old.pond_id is distinct from p.id) then
    raise exception 'This expense belongs to a previous cycle' using errcode='22023';
  end if;
  if tg_op='DELETE' then return old; end if;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=p.farm_id;
  day:=case when new.preparation_id is not null then public.pond_preparation_first_date(p.id,c.id) else greatest(c.stocking_date,coalesce(p.nursery_effective_date,c.stocking_date)) end;
  if new.expense_date is null or new.expense_date<day or new.expense_date>today
    or new.crop_id is distinct from c.id or new.category is distinct from 'Other expenses'
    or new.store_pl_record_id is not null or new.cycle_edit_request_id is not null
    or new.currency is distinct from 'INR' or new.amount is null or new.amount<=0
    or new.amount>999999999.99 or length(btrim(new.daily_input_type)) not between 1 and 80
    or btrim(new.daily_input_type)='Enter Manually' or length(coalesce(new.description,''))>300 then
    raise exception 'Check the expense date, type, amount and note' using errcode='22023';
  end if;
  if tg_op='UPDATE' and (new.id<>old.id or new.pond_id<>old.pond_id or new.crop_id<>old.crop_id) then
    raise exception 'Expense identity cannot be changed' using errcode='22023';
  end if;
  if tg_op='INSERT' and exists(select 1 from public.audit_logs where action='RECORD_DELETED'
    and entity_type='daily_other_expense' and entity_id=new.id) then
    raise exception 'This expense was deleted elsewhere. Reload before adding it again.' using errcode='40001';
  end if;
  new.daily_input_type:=btrim(new.daily_input_type);
  new.description:=nullif(btrim(new.description),'');
  new.updated_at:=case when tg_op='UPDATE' then greatest(clock_timestamp(),old.updated_at+interval '1 microsecond') else clock_timestamp() end;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.save_other_expense_inputs(p_pond uuid, p_crop uuid, p_date date, p_entries jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds; c public.pond_crop_cycles; item jsonb; previous public.manual_expenses;
  saved public.manual_expenses; today date; result jsonb:='[]'::jsonb; entry_id uuid; kind text; note text; cost numeric; revision timestamptz;
begin
  if not public.can_write_pond(p_pond) or not public.can_view_pond_financials(p_pond) then
    raise exception 'You do not have permission to manage these expenses' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond for update;
  select * into c from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  if p.id is null or c.id is distinct from p_crop then
    raise exception 'This pond cycle changed. Reload before saving.' using errcode='40001'; end if;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=p.farm_id;
  if p_date is null or p_date<public.pond_preparation_first_date(p.id,c.id) or p_date>today then
    raise exception 'Choose an expense date during the running cycle, up to today' using errcode='22023'; end if;
  if p_entries is null or jsonb_typeof(p_entries)<>'array' or jsonb_array_length(p_entries) not between 1 and 50 then
    raise exception 'Save between 1 and 50 expenses at a time' using errcode='22023'; end if;
  if (select count(*) from jsonb_array_elements(p_entries))<>(select count(distinct value->>'id') from jsonb_array_elements(p_entries)) then
    raise exception 'Duplicate expense identities' using errcode='22023'; end if;
  for item in select value from jsonb_array_elements(p_entries) loop
    entry_id:=(item->>'id')::uuid; kind:=btrim(item->>'type'); note:=nullif(btrim(item->>'note'),'');
    cost:=(item->>'amount')::numeric; revision:=nullif(item->>'revision','')::timestamptz;
    if entry_id is null or kind is null or cost is null or cost<=0 or cost>999999999.99
      or cost<>round(cost,2) then raise exception 'Enter a positive amount with up to 2 decimals' using errcode='22023'; end if;
    select * into previous from public.manual_expenses where id=entry_id for update;
    if found then
      if previous.pond_id<>p_pond or previous.crop_id is distinct from c.id or previous.daily_input_type is null then
        raise exception 'This expense belongs to another pond or cycle' using errcode='42501'; end if;
      if previous.expense_date=p_date and previous.daily_input_type=kind and previous.amount=cost
        and coalesce(previous.description,'')=coalesce(note,'') then
        result:=result||jsonb_build_array(to_jsonb(previous)); continue; end if;
      if revision is null or previous.updated_at is distinct from revision then
        raise exception 'This expense changed elsewhere. Reload before editing it.' using errcode='40001'; end if;
      update public.manual_expenses set expense_date=p_date,daily_input_type=kind,description=note,amount=cost
        where id=entry_id returning * into saved;
    else
      if revision is not null then raise exception 'This expense was removed elsewhere. Reload before saving.' using errcode='40001'; end if;
      insert into public.manual_expenses(id,pond_id,crop_id,expense_date,category,daily_input_type,description,amount,entered_by)
        values(entry_id,p_pond,c.id,p_date,'Other expenses',kind,note,cost,auth.uid()) returning * into saved;
    end if;
    result:=result||jsonb_build_array(to_jsonb(saved));
  end loop;
  return result;
end $function$;

CREATE OR REPLACE FUNCTION public.delete_other_expense_input(p_pond uuid, p_crop uuid, p_entry uuid, p_revision timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare previous public.manual_expenses;
begin
  if not public.can_write_pond(p_pond) or not public.can_view_pond_financials(p_pond) then
    raise exception 'You do not have permission to manage these expenses' using errcode='42501'; end if;
  perform 1 from public.ponds where id=p_pond for update;
  if (p_crop is not null and not exists(select 1 from public.pond_crop_cycles where id=p_crop and pond_id=p_pond and closed_at is null)) or (p_crop is null and exists(select 1 from public.pond_crop_cycles where pond_id=p_pond and closed_at is null)) then
    raise exception 'This pond cycle changed. Reload before deleting.' using errcode='40001'; end if;
  select * into previous from public.manual_expenses where id=p_entry for update;
  if not found then return; end if;
  if previous.pond_id<>p_pond or previous.crop_id is distinct from p_crop or previous.daily_input_type is null then
    raise exception 'This expense belongs to another pond or cycle' using errcode='42501'; end if;
  if p_revision is null or previous.updated_at is distinct from p_revision then
    raise exception 'This expense changed elsewhere. Reload before deleting it.' using errcode='40001'; end if;
  delete from public.manual_expenses where id=p_entry;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id)
    values(auth.uid(),'RECORD_DELETED','daily_other_expense',p_entry);
end $function$;

create or replace function public.get_other_expense_input(p_pond uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.pond_crop_cycles; context jsonb; rows jsonb;
begin
  if not public.can_write_pond(p_pond) or not public.can_view_pond_financials(p_pond) then
    raise exception 'You do not have permission to manage these expenses' using errcode='42501'; end if;
  context:=public.pond_preparation_summary(p_pond);
  select * into c from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  select coalesce(jsonb_agg(to_jsonb(e) order by e.expense_date desc,e.created_at,e.id),'[]'::jsonb) into rows
    from public.manual_expenses e where e.pond_id=p_pond and e.daily_input_type is not null
      and (case when c.id is not null then e.crop_id=c.id
        else e.preparation_id=nullif(context->>'preparation_id','')::uuid end);
  return jsonb_build_object('cycle_id',c.id,'stocking_date',c.stocking_date,
    'first_record_date',context->>'preparation_first_date','preparation_id',context->'preparation_id','expenses',rows);
end $$;

CREATE OR REPLACE FUNCTION public.validate_water_report_parameters()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_pond public.ponds;
begin
  if coalesce(current_setting('aqualedger.preparation_bind',true),'')='yes' then return new; end if;
  select * into v_pond from public.ponds where id=new.pond_id;
  if not found or not public.can_write_pond(new.pond_id) then
    raise exception 'Not authorized for this pond' using errcode='42501';
  end if;
  -- These contextual values cannot be spoofed by a caller. A legacy pond
  -- without a mapped boundary can supply an area for this report only.
  new.days_of_culture := case when new.preparation_id is not null and (new.crop_id is null or new.report_date<(select stocking_date from public.pond_crop_cycles where id=new.crop_id)) then null else new.report_date-coalesce(v_pond.culture_origin_date,v_pond.stocking_date) end;
  if v_pond.area_square_meters is not null then
    new.pond_area_acres := round((v_pond.area_square_meters / 4046.8564224)::numeric,4);
  end if;
  if new.days_of_culture < 0 or (new.carbonates is null and new.pond_area_acres is null) or
      new.pond_area_acres not between 0.0001 and 25000 then
    raise exception 'Report date and pond area must match the active pond'
      using errcode='22023';
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.validate_vibrio_report()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_pond public.ponds;
  v_cycle public.pond_crop_cycles;
  v_today date;
begin
  if coalesce(current_setting('aqualedger.preparation_bind',true),'')='yes' or (new.preparation_id is not null and public.pond_preparation_record_allowed(new.pond_id,new.preparation_id,new.crop_id,new.report_date)) then return new; end if;
  select * into v_pond from public.ponds where id = new.pond_id for share;
  if not found or not public.can_write_pond(v_pond.id)
      or new.entered_by is distinct from auth.uid() then
    raise exception 'Not authorized for this pond' using errcode = '42501';
  end if;
  select * into v_cycle from public.pond_crop_cycles
    where pond_id = v_pond.id and closed_at is null;
  if not found or v_pond.status <> 'ACTIVE' then
    raise exception 'Start a cycle before adding records';
  end if;
  new.crop_id := v_cycle.id;
  select (now() at time zone timezone)::date into v_today
    from public.farms where id = v_pond.farm_id;
  if new.report_date < v_cycle.stocking_date or new.report_date > v_today then
    raise exception 'Choose a date during the active cycle';
  end if;
  return new;
end $function$;

create or replace function public.guard_daily_lab_report() returns trigger
language plpgsql security definer set search_path='' as $$
declare p public.ponds; crop public.pond_crop_cycles; today date; entity text; occupied boolean;
begin
  if coalesce(current_setting('aqualedger.preparation_bind',true),'')='yes' then return new; end if;
  if tg_table_name not in ('pond_water_reports','pond_vibrio_reports') then
    raise exception 'Unknown report type' using errcode='22023'; end if;
  entity:=case tg_table_name when 'pond_water_reports' then 'pond_water_report' else 'pond_vibrio_report' end;
  select * into p from public.ponds where id=new.pond_id for update;
  if not public.can_write_pond(new.pond_id) or
     (tg_op='INSERT' and new.entered_by is distinct from auth.uid()) then
    raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into crop from public.pond_crop_cycles where pond_id=p.id and closed_at is null;
  if ((p.status is distinct from 'ACTIVE' or crop.id is null or new.crop_id is distinct from crop.id) and not public.pond_preparation_record_allowed(new.pond_id,new.preparation_id,new.crop_id,new.report_date)) or
     (tg_op='UPDATE' and (new.pond_id is distinct from old.pond_id or new.crop_id is distinct from old.crop_id)) then
    raise exception 'This report belongs to a previous or closed pond cycle.' using errcode='22023'; end if;
  select (now() at time zone f.timezone)::date into today from public.farms f where f.id=p.farm_id;
  if new.report_date is null or (new.report_date<greatest(crop.stocking_date,p.nursery_effective_date) and not public.pond_preparation_record_allowed(new.pond_id,new.preparation_id,new.crop_id,new.report_date)) or new.report_date>today then
    raise exception 'Choose a report date during the active pond cycle.' using errcode='22023'; end if;
  if tg_op='INSERT' and exists(select 1 from public.audit_logs where action='RECORD_DELETED'
      and entity_type=entity and entity_id=new.id) then
    raise exception 'This report was deleted elsewhere. Reload before adding it.' using errcode='40001'; end if;
  -- The pond lock makes simultaneous saves serial. Allow old same-day duplicates
  -- to be corrected or removed individually; the upgrade never discards data.
  if tg_op='INSERT' or new.report_date is distinct from old.report_date then
    execute format('select exists(select 1 from public.%I where pond_id=$1 and report_date=$2 and id<>$3)',tg_table_name)
      into occupied using new.pond_id,new.report_date,new.id;
    if occupied then
      raise exception 'Only one report of this type per pond per day. Edit the saved report for this date.' using errcode='22023'; end if;
  end if;
  new.updated_at:=case when tg_op='UPDATE' then greatest(clock_timestamp(),old.updated_at+interval '1 microsecond') else clock_timestamp() end;
  return new;
end $$;

CREATE OR REPLACE FUNCTION public.update_daily_report_observation(p_kind text, p_pond uuid, p_entry jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds; crop public.pond_crop_cycles; tab text; entity text; assignments text;
  entry_id uuid; revision timestamptz; previous jsonb; saved jsonb;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond for update;
  select * into crop from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  if ((p.status is distinct from 'ACTIVE' or crop.id is null) and not exists(select 1 from public.pond_preparations where pond_id=p_pond and crop_id is null)) then
    raise exception 'Start an active pond cycle first.' using errcode='22023'; end if;
  if p_kind='water' then
    tab:='pond_water_reports'; entity:='pond_water_report';
    assignments:='report_date=(s.r).report_date,ph=(s.r).ph,salinity=(s.r).salinity,carbonates=(s.r).carbonates,'||
      'bicarbonates=(s.r).bicarbonates,total_alkalinity=(s.r).total_alkalinity,calcium=(s.r).calcium,'||
      'magnesium=(s.r).magnesium,total_hardness=(s.r).total_hardness,potassium=(s.r).potassium,'||
      'sodium=(s.r).sodium,total_ammonia=(s.r).total_ammonia,'||
      'un_ionised_ammonia=(s.r).un_ionised_ammonia,nitrites=(s.r).nitrites,'||
      'notes=case when $1->>''update_water_notes''=''true'' then (s.r).notes else t.notes end';
  elsif p_kind='microbiology' then
    tab:='pond_vibrio_reports'; entity:='pond_vibrio_report';
    assignments:='report_date=(s.r).report_date,yellow_colonies=(s.r).yellow_colonies,green_colonies=(s.r).green_colonies';
  else raise exception 'Unknown report type' using errcode='22023'; end if;
  entry_id:=nullif(p_entry->>'id','')::uuid;
  revision:=nullif(p_entry->>'expected_revision','')::timestamptz;
  if entry_id is null or revision is null or p_entry->>'report_date' is null then
    raise exception 'Reload the saved report before editing it.' using errcode='40001'; end if;
  execute format('select to_jsonb(r) from public.%I r where r.id=$1 and r.pond_id=$2 for update',tab)
    into previous using entry_id,p_pond;
  if previous is null then raise exception 'This report was removed elsewhere. Reload before editing it.' using errcode='40001'; end if;
  if (previous->>'crop_id')::uuid is distinct from crop.id then
    raise exception 'This report belongs to a previous pond cycle.' using errcode='22023'; end if;
  if (previous->>'updated_at')::timestamptz is distinct from revision then
    raise exception 'This report changed elsewhere. Reload before editing it.' using errcode='40001'; end if;
  -- Water notes are now visible and editable as the shrimp condition note.
  -- Older clients cannot clear notes they do not display in their edit form.
  -- Stored context, plate counts, author and crop identity remain intact.
  execute format('update public.%I t set %s from (select jsonb_populate_record(null::public.%I,$1) r) s where t.id=$2 returning to_jsonb(t)',tab,assignments,tab)
    into saved using previous||p_entry,entry_id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(),'RECORD_UPDATED',entity,entry_id,previous,saved);
  return saved;
end $function$;

CREATE OR REPLACE FUNCTION public.delete_daily_report_observation(p_pond uuid, p_kind text, p_entry uuid, p_expected_revision timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.ponds; crop public.pond_crop_cycles; tab text; entity text; previous jsonb; exists_other boolean;
begin
  if not public.can_write_pond(p_pond) then raise exception 'Not authorized for this pond' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond for update;
  select * into crop from public.pond_crop_cycles where pond_id=p_pond and closed_at is null;
  if ((p.status is distinct from 'ACTIVE' or crop.id is null) and not exists(select 1 from public.pond_preparations where pond_id=p_pond and crop_id is null)) or p_entry is null then
    raise exception 'Start an active pond cycle first.' using errcode='22023'; end if;
  if p_kind='water' then tab:='pond_water_reports'; entity:='pond_water_report';
  elsif p_kind='microbiology' then tab:='pond_vibrio_reports'; entity:='pond_vibrio_report';
  else raise exception 'Unknown report type' using errcode='22023'; end if;
  execute format('select to_jsonb(r) from public.%I r where r.id=$1 and r.pond_id=$2 for update',tab)
    into previous using p_entry,p_pond;
  if previous is null then
    execute format('select exists(select 1 from public.%I where id=$1)',tab) into exists_other using p_entry;
    if exists_other then raise exception 'This report belongs to another pond.' using errcode='42501'; end if;
    return;
  end if;
  if (previous->>'crop_id')::uuid is distinct from crop.id then
    raise exception 'This report belongs to a previous pond cycle.' using errcode='22023'; end if;
  if p_expected_revision is null or (previous->>'updated_at')::timestamptz is distinct from p_expected_revision then
    raise exception 'This report changed elsewhere. Reload before deleting it.' using errcode='40001'; end if;
  execute format('delete from public.%I where id=$1',tab) using p_entry;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json)
    values(auth.uid(),'RECORD_DELETED',entity,p_entry,previous);
end $function$;

CREATE OR REPLACE FUNCTION public.get_pond_cycle_financials(p_pond uuid)
 RETURNS TABLE(feed_cost numeric, application_cost numeric, other_expenses numeric, total_expenditure numeric, estimated_stock_value numeric, transportation_cost numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not public.can_view_pond_financials(p_pond) and not public.is_platform_admin() then
    raise exception 'Financial access not granted' using errcode = '42501';
  end if;
  return query
  with crop as (
    select c.*, f.timezone from public.pond_crop_cycles c
      join public.ponds p on p.id = c.pond_id
      join public.farms f on f.id = p.farm_id
      where c.pond_id = p_pond order by c.stocking_date desc limit 1
  ), physical as (
    select
      (select coalesce(sum(f.cost_snapshot), 0) from public.pond_feed_entries f
        where f.pond_id = p_pond and f.inventory_product_id is not null and f.feed_date >= (select stocking_date from crop)
        and f.feed_date <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)) feed_amount,
      (select coalesce(sum(a.amount), 0) from public.pond_application_entries a
        where a.pond_id = p_pond and a.inventory_product_id is not null and exists(select 1 from public.pond_cycle_record_links l where l.source_table='pond_application_entries' and l.record_id=a.id::text and l.crop_id=(select id from crop))
        and coalesce(a.treatment_date, (a.application_date at time zone (select timezone from crop))::date)
          <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)) application_amount
  ), expenses as (
    select coalesce(sum(e.amount), 0) other_amount,
      coalesce(sum(e.amount) filter (where lower(e.category) like '%transport%'), 0) transport_amount
    from public.manual_expenses e where e.pond_id = p_pond
      and (e.preparation_id is null or e.crop_id=(select id from crop)) and (e.crop_id is null or e.crop_id=(select id from crop)) and (
      not exists (select 1 from crop) or
      (e.expense_date <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)
        and (e.crop_id=(select id from crop) or e.expense_date >= (select stocking_date from crop) or
          not exists (select 1 from public.pond_crop_cycles old
            where old.pond_id = p_pond and old.stocking_date < (select stocking_date from crop))))
    )
  ), inbound as (
    select coalesce(sum(a.feed_cost_rupees), 0) feed_amount,
      coalesce(sum(a.application_cost_rupees), 0) application_amount,
      coalesce(sum(a.pl_cost_rupees + a.transport_cost_rupees + a.other_cost_rupees), 0) other_amount,
      coalesce(sum(a.transport_cost_rupees), 0) transport_amount
    from public.pond_nursery_transfer_allocations a
      where a.destination_crop_id = (select id from crop)
  ), outbound as (
    select coalesce(sum(a.feed_cost_rupees), 0) feed_amount,
      coalesce(sum(a.application_cost_rupees), 0) application_amount,
      coalesce(sum(a.pl_cost_rupees + a.transport_cost_rupees + a.other_cost_rupees), 0) other_amount,
      coalesce(sum(a.transport_cost_rupees), 0) transport_amount
    from public.pond_nursery_transfer_allocations a
      where a.source_crop_id = (select id from crop)
  )
  select
    (physical.feed_amount + inbound.feed_amount - outbound.feed_amount)::numeric,
    (physical.application_amount + inbound.application_amount - outbound.application_amount)::numeric,
    (expenses.other_amount + inbound.other_amount - outbound.other_amount)::numeric,
    (physical.feed_amount + physical.application_amount + expenses.other_amount +
      inbound.feed_amount + inbound.application_amount + inbound.other_amount -
      outbound.feed_amount - outbound.application_amount - outbound.other_amount)::numeric,
    public.get_live_pond_stock_value(p_pond),
    (expenses.transport_amount + inbound.transport_amount - outbound.transport_amount)::numeric
  from physical cross join expenses cross join inbound cross join outbound
    ;
end $function$;

CREATE OR REPLACE FUNCTION public.get_inventory_pond_usage(p_farm uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.stocking_date desc,s.pond_name) from (
 select c.id,c.pond_id,p.name pond_name,c.stocking_date,c.closed_at,
   coalesce((select sum(e.cost_snapshot) from public.pond_feed_entries e where e.pond_id=p.id and e.inventory_product_id is not null and e.feed_date>=c.stocking_date
     and (c.closed_at is null or e.feed_date<=(c.closed_at at time zone f.timezone)::date)),0)
   +coalesce((select sum(e.amount) from public.pond_application_entries e where e.pond_id=p.id and e.inventory_product_id is not null
     and exists(select 1 from public.pond_cycle_record_links l where l.source_table='pond_application_entries' and l.record_id=e.id::text and l.crop_id=c.id)
     and (c.closed_at is null or coalesce(e.treatment_date,(e.application_date at time zone f.timezone)::date)<=(c.closed_at at time zone f.timezone)::date)),0) total_cost
 from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id join public.farms f on f.id=p.farm_id
 where p.farm_id=p_farm and public.can_view_pond_financials(p.id)) s),'[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.preview_nursery_shift(p_source_pond_id uuid, p_destination_pond_id uuid, p_shifted_pl bigint, p_shift_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_source public.ponds;
  v_target public.ponds;
  v_crop public.pond_crop_cycles;
  v_original bigint;
  v_remaining bigint;
  v_today date;
  v_timezone text;
  v_origin date;
  v_ratio numeric;
  v_feed_kg numeric := 0;
  v_feed_cost numeric := 0;
  v_pl_cost numeric := 0;
  v_transport_cost numeric := 0;
  v_application_cost numeric := 0;
  v_other_cost numeric := 0;
begin
  if not public.has_app_data_access() then
    raise exception 'Active farm access required' using errcode = '42501';
  end if;
  select * into v_source from public.ponds where id = p_source_pond_id;
  if not found or not exists (
    select 1 from public.farms f where f.id = v_source.farm_id
      and f.owner_user_id = auth.uid() and f.archived_at is null
  ) then
    raise exception 'Only the farm owner can shift this crop'
      using errcode = '42501';
  end if;
  if v_source.status <> 'ACTIVE' or v_source.stocking_date is null then
    raise exception 'Choose a stocked, active source pond'
      using errcode = '22023';
  end if;
  select * into v_crop from public.pond_crop_cycles
    where pond_id = v_source.id and closed_at is null;
  if not found then
    raise exception 'Source pond has no active crop' using errcode = '22023';
  end if;
  select f.timezone, (now() at time zone f.timezone)::date
    into v_timezone, v_today from public.farms f where f.id = v_source.farm_id;
  if p_shift_date is null or p_shift_date < coalesce(
      v_source.nursery_effective_date, v_source.stocking_date
    ) or p_shift_date > v_today then
    raise exception 'Choose a shifting date during the active source crop'
      using errcode = '22023';
  end if;
  if p_destination_pond_id is not null then
    select * into v_target from public.ponds where id = p_destination_pond_id;
    if not found or v_target.id = v_source.id or
       v_target.farm_id <> v_source.farm_id then
      raise exception 'Choose another pond in the same farm'
        using errcode = '22023';
    end if;
    if v_target.status = 'CLOSED' and v_target.closed_at is not null and
       p_shift_date < (v_target.closed_at at time zone v_timezone)::date then
      raise exception 'Shifting date must be on or after the destination was closed'
        using errcode = '22023';
    end if;
  end if;

  select source_original_stocked_pl into v_original
    from public.pond_nursery_transfers
    where source_crop_id = v_crop.id
    order by created_at, id limit 1;
  v_original := coalesce(v_original, v_source.total_stocked_pl);
  select v_original - coalesce(sum(pl_shifted), 0) into v_remaining
    from public.pond_nursery_transfers where source_crop_id = v_crop.id;
  if p_shifted_pl is null or p_shifted_pl < 1 or
     p_shifted_pl >= v_remaining then
    raise exception 'Shift fewer than the % shrimp remaining in the source pond',
      greatest(v_remaining, 0) using errcode = '22023';
  end if;
  v_ratio := p_shifted_pl::numeric / v_original;
  v_origin := coalesce(v_source.culture_origin_date, v_source.stocking_date);

  -- These are actual source records through the end of the shifting day.
  select coalesce(sum(e.quantity_kg), 0),
         coalesce(sum(e.cost_snapshot) filter (where e.inventory_product_id is not null), 0)
    into v_feed_kg, v_feed_cost
    from public.pond_feed_entries e
    join public.pond_cycle_record_links l
      on l.source_table='pond_feed_entries' and l.record_id=e.id::text
    where e.pond_id = v_source.id and l.crop_id=v_crop.id and e.feed_date <= p_shift_date
      and e.feed_date >= coalesce(v_source.nursery_effective_date,
                               v_source.stocking_date);
  select v_feed_kg + coalesce(sum(t.inherited_feed_kg), 0)
    into v_feed_kg from public.pond_nursery_transfers t
    where t.destination_crop_id = v_crop.id;
  select v_feed_cost + coalesce(sum(a.feed_cost_rupees), 0),
         v_pl_cost + coalesce(sum(a.pl_cost_rupees), 0),
         v_transport_cost + coalesce(sum(a.transport_cost_rupees), 0),
         v_application_cost + coalesce(sum(a.application_cost_rupees), 0),
         v_other_cost + coalesce(sum(a.other_cost_rupees), 0)
    into v_feed_cost, v_pl_cost, v_transport_cost,
         v_application_cost, v_other_cost
    from public.pond_nursery_transfer_allocations a
    where a.destination_crop_id = v_crop.id;

  select v_pl_cost + coalesce(sum(amount) filter (
           where lower(category) like '%pl purchase%' or
                 lower(category) like '%seed%'), 0),
         v_transport_cost + coalesce(sum(amount) filter (
           where lower(category) like '%transport%'), 0),
         v_other_cost + coalesce(sum(amount) filter (
           where lower(category) not like '%pl purchase%' and
                 lower(category) not like '%seed%' and
                 lower(category) not like '%transport%'), 0)
    into v_pl_cost, v_transport_cost, v_other_cost
    from public.manual_expenses
    where pond_id = v_source.id and (preparation_id is null or crop_id=v_crop.id) and (crop_id is null or crop_id=v_crop.id) and (
      crop_id=v_crop.id or expense_date >= v_source.stocking_date or not exists (
        select 1 from public.pond_crop_cycles old
          where old.pond_id = v_source.id and old.stocking_date < v_source.stocking_date
      )
    ) and (
      expense_date <= p_shift_date or description in (
        'Total PL price entered during pond creation',
        'Transportation and other expenses entered during pond creation',
        'Total PL price for pond setup',
        'Transportation and other expenses for pond setup'
      )
    );
  select v_application_cost + coalesce(sum(e.amount) filter (where e.inventory_product_id is not null), 0)
    into v_application_cost
    from public.pond_application_entries e
    join public.pond_cycle_record_links l
      on l.source_table='pond_application_entries' and l.record_id=e.id::text
    where e.pond_id = v_source.id and l.crop_id=v_crop.id and
      coalesce(e.treatment_date,
        (e.application_date at time zone v_timezone)::date) <= p_shift_date;

  return jsonb_build_object(
    'share_percent', round(v_ratio * 100, 6),
    'source_original_stocked_pl', v_original,
    'source_remaining_pl_before', v_remaining,
    'source_remaining_pl_after', v_remaining - p_shifted_pl,
    'inherited_feed_kg', round(v_feed_kg * v_ratio, 3),
    'inherited_feed_cost_rupees', round(v_feed_cost * v_ratio, 2),
    'inherited_pl_cost_rupees', round(v_pl_cost * v_ratio, 2),
    'inherited_transport_cost_rupees', round(v_transport_cost * v_ratio, 2),
    'inherited_application_cost_rupees',
      round(v_application_cost * v_ratio, 2),
    'inherited_other_cost_rupees', round(v_other_cost * v_ratio, 2),
    'doc_on_shift_date', p_shift_date - v_origin,
    'doc_next_day', p_shift_date - v_origin + 2,
    'destination_needs_close',
      p_destination_pond_id is not null and
      not (v_target.status = 'CLOSED' or
        (v_target.status = 'ACTIVE' and
         v_target.total_stocked_pl = 0 and not exists (
           select 1 from public.pond_crop_cycles c
           where c.pond_id = v_target.id and c.closed_at is null
         )))
  );
end $function$;
-- Existing grants are retained by CREATE OR REPLACE. Internal trigger functions
-- stay private; only the already authorized save/read RPCs are callable.
-- Preparation observations retain their crop when stocking details are corrected.
CREATE OR REPLACE FUNCTION public.edit_running_pond_cycle(p_pond_id uuid, p_crop_id uuid, p_request_id uuid, p_total_seed bigint, p_stocking_date date, p_batch_month date, p_check_trays integer, p_hatchery text, p_species species, p_previous_feed_kg numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.ponds; c public.pond_crop_cycles; s public.pond_seed_stockings;
  prior public.pond_cycle_edit_requests; f uuid; payload jsonb; today date; tz text;
  delta bigint; purchased_delta bigint:=0; bonus_delta bigint:=0; new_purchased bigint; new_bonus bigint;
  available_p numeric; available_b numeric; allocation_cost numeric; cost_change numeric:=0;
  pool_quantity numeric; pool_cost numeric; return_cost numeric:=0; last_closed date; earliest date;
  before_state jsonb; after_state jsonb; immutable_stock boolean;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select farm_id into f from public.ponds where id=p_pond_id;
  -- All Store writers take this lock first. Recheck ownership while locking.
  perform 1 from public.farms where id=f and owner_user_id=auth.uid() and archived_at is null for update;
  if not found then raise exception 'Only the farm owner can edit this cycle' using errcode='42501'; end if;
  select * into p from public.ponds where id=p_pond_id for update;
  if p.farm_id is distinct from f then raise exception 'Pond details changed. Reopen Edit Cycle.' using errcode='40001'; end if;
  select * into c from public.pond_crop_cycles where id=p_crop_id and pond_id=p.id for update;
  if c.id is null then raise exception 'Cycle not found for this pond' using errcode='22023'; end if;
  payload:=jsonb_build_array(p_pond_id,p_crop_id,p_total_seed,p_stocking_date,p_batch_month,
    p_check_trays,btrim(p_hatchery),p_species,p_previous_feed_kg);
  if p_request_id is null then raise exception 'Reopen Edit Cycle and try again' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_id::text,0));
  select * into prior from public.pond_cycle_edit_requests where id=p_request_id;
  if found then
    if prior.entered_by is distinct from auth.uid() or prior.request_payload is distinct from payload then
      raise exception 'This edit request was already used with different details' using errcode='22023';
    end if;
    return prior.crop_id;
  end if;
  if c.closed_at is not null or p.status<>'ACTIVE' then
    raise exception 'Only a running cycle can be edited' using errcode='22023'; end if;
  select timezone,(now() at time zone timezone)::date into tz,today from public.farms where id=f;
  if p_total_seed is null or p_total_seed not between 1 and 1000000000
    or p_stocking_date is null or p_stocking_date<date '2015-01-01' or p_stocking_date>today
    or p_batch_month is null or extract(day from p_batch_month)<>1 or p_batch_month<date '2015-01-01'
    or extract(year from p_batch_month)>extract(year from today)+1
    or p_check_trays is null or p_check_trays not between 1 and 100
    or nullif(btrim(p_hatchery),'') is null or length(btrim(p_hatchery))>120 or p_species is null then
    raise exception 'Complete all cycle details with valid values' using errcode='22023'; end if;
  if p_previous_feed_kg is not null and (p_previous_feed_kg<0 or p_previous_feed_kg>999999999.999
      or p_previous_feed_kg<>round(p_previous_feed_kg,3)) then
    raise exception 'Previous feed must be non-negative kg with at most three decimals' using errcode='22023'; end if;
  -- Moving a date must never hide saved observations or cross another crop.
  if p_stocking_date is distinct from c.stocking_date then
    select max((closed_at at time zone tz)::date) into last_closed
      from public.pond_crop_cycles where pond_id=p.id and id<>c.id;
    if p_stocking_date<=last_closed then raise exception 'Stocking date must be after the previous cycle closed' using errcode='22023'; end if;
    select min(record_day) into earliest from (
      select e.feed_date as record_day from public.pond_feed_entries e join public.pond_cycle_record_links l
        on l.source_table='pond_feed_entries' and l.record_id=e.id::text where l.crop_id=c.id
      union all select e.sample_date from public.count_samples e join public.pond_cycle_record_links l
        on l.source_table='count_samples' and l.record_id=e.id::text where l.crop_id=c.id
      union all select coalesce(e.treatment_date,(e.application_date at time zone tz)::date)
        from public.pond_application_entries e join public.pond_cycle_record_links l
        on l.source_table='pond_application_entries' and l.record_id=e.id::text where l.crop_id=c.id and e.preparation_id is null
      union all select e.feed_date from public.pond_feed_day_details e join public.pond_cycle_record_links l
        on l.source_table='pond_feed_day_details' and l.record_id=e.pond_id::text||':'||e.feed_date::text where l.crop_id=c.id
      union all select feeding_date from public.pond_tray_checks where crop_id=c.id
      union all select report_date from public.pond_water_reports where crop_id=c.id and preparation_id is null
      union all select report_date from public.pond_vibrio_reports where crop_id=c.id and preparation_id is null
      union all select harvest_date from public.pond_harvest_records where crop_id=c.id
    ) records;
    if p_stocking_date>earliest then raise exception 'Stocking date cannot be after existing cycle observations' using errcode='22023'; end if;
    if c.previous_feed_kg is not null and p_stocking_date>c.previous_feed_through+1 then
      raise exception 'Stocking date cannot be after the previous-feed period' using errcode='22023'; end if;
  end if;
  if (select count(*) from public.pond_seed_stockings where crop_id=c.id)<>1 then
    raise exception 'This cycle has missing or multiple stocking records. Contact support for reconciliation.' using errcode='22023'; end if;
  select * into s from public.pond_seed_stockings where crop_id=c.id for update;
  immutable_stock:=s.seed_agreement_id is not null or exists(
    select 1 from public.pond_nursery_transfers t where t.source_crop_id=c.id or t.destination_crop_id=c.id);
  if immutable_stock and (p_total_seed<>p.total_stocked_pl or p_stocking_date<>c.stocking_date or p_species<>c.species) then
    raise exception 'PL, stocking date and species are fixed for hatchery allocations and nursery transfers' using errcode='22023'; end if;
  if p_previous_feed_kg is distinct from c.previous_feed_kg and exists(
      select 1 from public.pond_nursery_transfers t where t.source_crop_id=c.id or t.destination_crop_id=c.id) then
    raise exception 'Previous feed is fixed after a nursery transfer to preserve inherited feed history' using errcode='22023'; end if;
  if p_species<>c.species and (exists(select 1 from public.pond_cycle_record_links where crop_id=c.id
      and source_table in ('pond_feed_entries','pond_application_entries','count_samples','harvests'))
      or exists(select 1 from public.pond_harvest_records where crop_id=c.id)) then
    raise exception 'Species cannot change after feed, treatment, sampling or harvest records exist' using errcode='22023'; end if;
  delta:=p_total_seed-p.total_stocked_pl;
  new_purchased:=p.purchased_pl; new_bonus:=p.bonus_pl;
  before_state:=jsonb_build_object('cycle',to_jsonb(c),'purchased_pl',p.purchased_pl,'bonus_pl',p.bonus_pl);
  if delta<>0 then
    if c.from_store then
      -- The original removal and prior adjustments form this crop's carrying
      -- value. Returns restore that value, not today's unrelated Store price.
      select coalesce(-m.cost_delta,0)+coalesce((select sum(e.cost_delta)
        from public.pond_cycle_edit_requests e where e.crop_id=c.id),0) into allocation_cost
        from public.store_pl_cost_movements m where m.store_pl_record_id=c.id;
      if allocation_cost is null or allocation_cost<0 then
        raise exception 'The saved Store allocation needs reconciliation before changing PL' using errcode='22023'; end if;
      if delta>0 then
        select coalesce(sum(case when removing then -purchased_pl else purchased_pl end),0),
          coalesce(sum(case when removing then -bonus_pl else bonus_pl end),0)
          into available_p,available_b from public.store_pl_records where farm_id=f;
        if available_p<0 or available_b<0 or delta>available_p+available_b then
          raise exception 'Not enough PL in Store for this increase' using errcode='22023'; end if;
        bonus_delta:=floor(delta*available_b/(available_p+available_b))::bigint;
        purchased_delta:=delta-bonus_delta;
        select coalesce(sum(quantity_delta),0),coalesce(sum(cost_delta),0)
          into pool_quantity,pool_cost from public.store_pl_cost_movements where farm_id=f;
        if pool_quantity<delta or pool_cost<0 then raise exception 'Not enough valued PL in Store' using errcode='22023'; end if;
        cost_change:=case when delta=pool_quantity then pool_cost else round(pool_cost*delta/pool_quantity,2) end;
      else
        bonus_delta:=-floor((-delta)::numeric*p.bonus_pl/p.total_stocked_pl)::bigint;
        purchased_delta:=delta-bonus_delta;
        return_cost:=round(allocation_cost*(-delta)/p.total_stocked_pl,2);
        cost_change:=-return_cost;
      end if;
    else
      bonus_delta:=case when delta<0 then -floor((-delta)::numeric*p.bonus_pl/p.total_stocked_pl)::bigint else 0 end;
      purchased_delta:=delta-bonus_delta;
    end if;
    new_purchased:=p.purchased_pl+purchased_delta;new_bonus:=p.bonus_pl+bonus_delta;
  end if;
  after_state:=jsonb_build_object('purchased_pl',new_purchased,'bonus_pl',new_bonus,
    'stocking_date',p_stocking_date,'batch_month',p_batch_month,'check_tray_count',p_check_trays,
    'hatchery_name',btrim(p_hatchery),'species',p_species,'previous_feed_kg',p_previous_feed_kg);
  insert into public.pond_cycle_edit_requests(id,pond_id,crop_id,entered_by,request_payload,
    purchased_delta,bonus_delta,cost_delta,before_json,after_json)
    values(p_request_id,p.id,c.id,auth.uid(),payload,purchased_delta,bonus_delta,cost_change,before_state,after_state);
  if c.from_store and delta<>0 then
    if exists(select 1 from public.store_pl_records where id=p_request_id) then
      raise exception 'Request already used for another Store record' using errcode='22023'; end if;
    insert into public.store_pl_records(id,farm_id,record_date,removing,purchased_pl,bonus_pl,
      each_pl_price_rupees,total_pl_price,transportation_charges,entered_by,request_payload,cycle_edit_request_id)
      values(p_request_id,f,today,delta>0,abs(purchased_delta),abs(bonus_delta),0,
        return_cost,0,auth.uid(),payload,p_request_id);
    if (select -cost_delta from public.store_pl_cost_movements where store_pl_record_id=p_request_id) is distinct from cost_change then
      raise exception 'Store PL value changed. Reopen Edit Cycle.' using errcode='40001'; end if;
    insert into public.manual_expenses(id,pond_id,crop_id,store_pl_record_id,cycle_edit_request_id,
      expense_date,category,description,amount,entered_by)
      values(p_request_id,p.id,c.id,p_request_id,p_request_id,today,'PL purchase',
        case when delta>0 then 'Additional PL from Store' else 'PL returned to Store' end,cost_change,auth.uid());
  end if;
  update public.pond_crop_cycles set species=p_species,stocking_date=p_stocking_date,batch_month=p_batch_month,
    check_tray_count=p_check_trays,hatchery_name=btrim(p_hatchery),previous_feed_kg=p_previous_feed_kg,
    previous_feed_through=case when p_previous_feed_kg is null then null
      else coalesce(c.previous_feed_through,c.registered_on-1) end where id=c.id;
  -- Observation rows are deliberately untouched, including their tray arrays.
  update public.ponds set purchased_pl=new_purchased,bonus_pl=new_bonus,species=p_species,
    stocking_date=p_stocking_date,planned_stocking_date=p_stocking_date,planned_total_seed=p_total_seed,
    batch_month=p_batch_month,check_tray_count=p_check_trays,hatchery_name=btrim(p_hatchery) where id=p.id;
  if not immutable_stock then
    update public.pond_seed_stockings set purchased_pl=new_purchased,bonus_pl=new_bonus,
      stocking_date=p_stocking_date,supplier_name=btrim(p_hatchery) where id=s.id;
  end if;
  perform public.refresh_feed_derived_biomass(p.id);
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,before_json,after_json)
    values(auth.uid(),'CYCLE_EDITED','pond_crop_cycle',c.id,before_state,after_state);
  return c.id;
end $function$;

CREATE OR REPLACE FUNCTION public.correct_pond_stocking(p_stocking_id uuid, p_purchased bigint, p_bonus bigint, p_stocking_date date)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.pond_seed_stockings;
  p public.ponds;
  a public.seed_agreements;
  c public.pond_crop_cycles;
  used_p bigint;
  used_b bigint;
  v_today date;
  v_pond_id uuid;
begin
  if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
  select pond_id into v_pond_id from public.pond_seed_stockings where id=p_stocking_id;
  if not found then raise exception 'Stocking record not found'; end if;
  select * into p from public.ponds where id=v_pond_id for update;
  if not exists(select 1 from public.farms where id=p.farm_id and owner_user_id=auth.uid() and archived_at is null) then
    raise exception 'Only the farm owner can correct this stocking' using errcode='42501';
  end if;
  select * into s from public.pond_seed_stockings where id=p_stocking_id for update;
  select (now() at time zone timezone)::date into v_today from public.farms where id=p.farm_id;
  if s.entered_by<>auth.uid() then raise exception 'Only the farmer who recorded this stocking can correct it' using errcode='42501'; end if;
  if s.created_at <= now() - interval '48 hours' then raise exception 'Stocking is locked after 48 hours'; end if;
  if p_purchased is null or p_bonus is null or p_purchased<0 or p_bonus<0
    or p_purchased>1000000000 or p_bonus>1000000000 or p_purchased+p_bonus<=0
    or p_stocking_date is null or p_stocking_date>v_today or p_stocking_date<'2015-01-01'::date then
    raise exception 'Check stocking quantities and date';
  end if;
  select * into c from public.pond_crop_cycles where id=s.crop_id for update;
  if not found or c.closed_at is not null or p.status<>'ACTIVE' then
    raise exception 'Only an active crop can be corrected' using errcode='22023'; end if;
  if c.from_store or exists(select 1 from public.pond_cycle_edit_requests where crop_id=c.id) then
    raise exception 'Use Edit Cycle to keep PL Store stock and its cost in sync' using errcode='22023'; end if;
  if exists(select 1 from public.pond_feed_entries where pond_id=p.id and feed_date<p_stocking_date)
    or exists(select 1 from public.count_samples where pond_id=p.id and sample_date<p_stocking_date)
    or exists(select 1 from public.pond_application_entries where pond_id=p.id and preparation_id is null and treatment_date<p_stocking_date)
    or exists(select 1 from public.pond_water_reports where crop_id=c.id and preparation_id is null and report_date<p_stocking_date)
    or exists(select 1 from public.pond_vibrio_reports where crop_id=c.id and preparation_id is null and report_date<p_stocking_date)
    or exists(select 1 from public.pond_harvest_records where crop_id=c.id and harvest_date<p_stocking_date)
    or exists(select 1 from public.pond_feed_day_details where pond_id=p.id and feed_date<p_stocking_date)
    or exists(select 1 from public.pond_tray_checks t join public.farms f on f.id=p.farm_id
      where t.crop_id=c.id and (t.feeding_at at time zone f.timezone)::date<p_stocking_date) then
    raise exception 'Stocking cannot be moved after existing pond records' using errcode='22023';
  end if;
  if s.seed_agreement_id is not null then
    select * into a from public.seed_agreements where id=s.seed_agreement_id for update;
    if not found or a.farmer_user_id<>auth.uid() or a.farm_id is distinct from p.farm_id or a.status<>'CONFIRMED' then
      raise exception 'Purchase details no longer match this stocking';
    end if;
    if p_stocking_date<a.purchase_date then raise exception 'Stocking date does not match the purchase'; end if;
    select coalesce(sum(purchased_pl),0),coalesce(sum(bonus_pl),0)
      into used_p,used_b from public.pond_seed_stockings
      where seed_agreement_id=a.id and id<>s.id;
    if used_p+p_purchased>a.purchased_seed then
      raise exception 'Only % purchased PL are available. Reduce another pond allocation first.', a.purchased_seed-used_p;
    end if;
    if used_b+p_bonus>a.bonus_seed then
      raise exception 'Only % bonus PL are available. Reduce another pond allocation first.', a.bonus_seed-used_b;
    end if;
  end if;
  update public.pond_seed_stockings
    set purchased_pl=p_purchased, bonus_pl=p_bonus, stocking_date=p_stocking_date
    where id=s.id;
  update public.pond_crop_cycles set stocking_date=p_stocking_date where id=c.id;
  update public.ponds set stocking_date=p_stocking_date, purchased_pl=p_purchased, bonus_pl=p_bonus where id=p.id;
  insert into public.audit_logs(actor_user_id,action,entity_type,entity_id,after_json)
    values(auth.uid(),'POND_STOCKING_CORRECTED','pond_seed_stocking',s.id,
      jsonb_build_object('pond_id',p.id,'agreement_id',s.seed_agreement_id,'purchased_pl',p_purchased,'bonus_pl',p_bonus));
  return s.id;
end $function$;

CREATE OR REPLACE FUNCTION public.get_store_crop_report(p_crop uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c public.pond_crop_cycles; tz text; finish date; expenses jsonb; transfers jsonb;
  v_today date; v_pond_name text;
begin
 select * into c from public.pond_crop_cycles where id=p_crop;
 if c.id is null or not public.can_view_pond_financials(c.pond_id) then
   raise exception 'Financial access not granted' using errcode='42501'; end if;
 select f.timezone,p.name into tz,v_pond_name from public.ponds p join public.farms f on f.id=p.farm_id where p.id=c.pond_id;
 v_today:=(now() at time zone tz)::date;
 finish:=coalesce((c.closed_at at time zone tz)::date,v_today);
 select jsonb_build_object(
   'PL',coalesce(sum(e.amount) filter(where (lower(e.category) like '%pl purchase%' or lower(e.category) like '%seed%' or lower(e.category) like '%postlarv%') and lower(e.category) not like '%transport%'),0),
   'Transportation',coalesce(sum(e.amount) filter(where lower(e.category) like '%transport%'),0),
   'Other expenses',coalesce(sum(e.amount) filter(where lower(e.category) not like '%pl purchase%' and lower(e.category) not like '%seed%' and lower(e.category) not like '%postlarv%' and lower(e.category) not like '%transport%'),0))
 into expenses from public.manual_expenses e where e.pond_id=c.pond_id
   and (e.preparation_id is null or e.crop_id=c.id) and (e.crop_id is null or e.crop_id=c.id) and e.expense_date<=finish
   and (e.crop_id=c.id or e.expense_date>=c.stocking_date or not exists(select 1 from public.pond_crop_cycles old where old.pond_id=c.pond_id and old.stocking_date<c.stocking_date));
 select jsonb_build_object(
   'Feed',coalesce(sum(case when a.destination_crop_id=c.id then a.feed_cost_rupees else -a.feed_cost_rupees end),0),
   'PL',coalesce(sum(case when a.destination_crop_id=c.id then a.pl_cost_rupees else -a.pl_cost_rupees end),0),
   'Transportation',coalesce(sum(case when a.destination_crop_id=c.id then a.transport_cost_rupees else -a.transport_cost_rupees end),0),
   'Treatments',coalesce(sum(case when a.destination_crop_id=c.id then a.application_cost_rupees else -a.application_cost_rupees end),0),
   'Other expenses',coalesce(sum(case when a.destination_crop_id=c.id then a.other_cost_rupees else -a.other_cost_rupees end),0))
 into transfers from public.pond_nursery_transfer_allocations a where a.source_crop_id=c.id or a.destination_crop_id=c.id;
 return jsonb_build_object('crop_id',c.id,'pond_name',v_pond_name,'stocking_date',c.stocking_date,
   'culture_origin_date',coalesce(c.culture_origin_date,c.stocking_date),'end_date',finish,
   'closed',c.closed_at is not null,'rows',public.get_inventory_crop_usage(c.id),
   'expenses',expenses,'transfers',transfers);
end $function$;

-- Nursery stocking creates a successor pond ID in the existing lifecycle.
-- Pending preparation follows that physical destination into its actual crop.
create or replace function public.move_preparation_for_nursery_stocking() returns trigger
language plpgsql security definer set search_path='' as $$
declare sid uuid; bind_setting text; inventory_setting text; inline_setting text;
 c public.pond_crop_cycles;
begin
 if new.previous_destination_pond_id is null then return new; end if;
 select id into sid from public.pond_preparations
   where pond_id=new.previous_destination_pond_id and crop_id is null for update;
 if sid is null then return new; end if;
 select * into c from public.pond_crop_cycles where id=new.destination_crop_id;
 bind_setting:=coalesce(current_setting('aqualedger.preparation_bind',true),'');
 inventory_setting:=coalesce(current_setting('aqualedger.inventory_write',true),'');
 inline_setting:=coalesce(current_setting('aqualedger.inline_record_write',true),'');
 perform set_config('aqualedger.preparation_bind','yes',true);
 perform set_config('aqualedger.inventory_write','yes',true);
 perform set_config('aqualedger.inline_record_write','yes',true);
 update public.pond_preparations set pond_id=new.destination_pond_id,crop_id=c.id where id=sid;
 update public.manual_expenses set pond_id=new.destination_pond_id,crop_id=c.id where preparation_id=sid;
 update public.pond_water_reports set pond_id=new.destination_pond_id,crop_id=c.id,
   days_of_culture=case when report_date<c.stocking_date then null
      else report_date-coalesce(c.culture_origin_date,c.stocking_date) end where preparation_id=sid;
 update public.pond_vibrio_reports set pond_id=new.destination_pond_id,crop_id=c.id where preparation_id=sid;
 update public.pond_application_entries set pond_id=new.destination_pond_id where preparation_id=sid;
 update public.inventory_usage set pond_id=new.destination_pond_id,crop_id=c.id where preparation_id=sid;
 perform set_config('aqualedger.preparation_bind',bind_setting,true);
 perform set_config('aqualedger.inventory_write',inventory_setting,true);
 perform set_config('aqualedger.inline_record_write',inline_setting,true);
 return new;
end $$;
revoke all on function public.move_preparation_for_nursery_stocking() from public,anon,authenticated;
drop trigger if exists zz_move_preparation_to_nursery_crop on public.pond_nursery_transfers;
create trigger zz_move_preparation_to_nursery_crop after insert on public.pond_nursery_transfers
 for each row execute function public.move_preparation_for_nursery_stocking();

create or replace function public.enforce_nursery_effective_date()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_earliest date;
  v_timezone text;
  v_value text;
  v_day date;
begin
  if coalesce(current_setting('aqualedger.preparation_bind',true),'')='yes' then return new; end if;
  select p.nursery_effective_date, f.timezone into v_earliest, v_timezone
    from public.ponds p join public.farms f on f.id = p.farm_id
    where p.id = new.pond_id;
  if v_earliest is null then return new; end if;
  v_value := to_jsonb(new)->>tg_argv[0];
  if v_value is null and tg_table_name = 'pond_application_entries' then
    v_value := to_jsonb(new)->>'application_date';
    v_day := (v_value::timestamptz at time zone v_timezone)::date;
  elsif v_value is null then
    return new;
  elsif tg_argv[1] = 'timestamp' then
    v_day := (v_value::timestamptz at time zone v_timezone)::date;
  else
    v_day := v_value::date;
  end if;
  if nullif(to_jsonb(new)->>'preparation_id','') is not null and public.pond_preparation_record_allowed(new.pond_id,(to_jsonb(new)->>'preparation_id')::uuid,(select crop_id from public.pond_preparations where id=(to_jsonb(new)->>'preparation_id')::uuid),v_day) then return new; end if;
  if v_day < v_earliest then
    raise exception 'New records for a shifted pond start on %, at inherited DOC',
      v_earliest using errcode = '22023';
  end if;
  return new;
end $$;

notify pgrst,'reload schema';
commit;
