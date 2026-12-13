-- Permanent pond cycle numbers and a read-only, cycle-scoped history API.
-- Existing observations and financial snapshots are preserved in place.
begin;

alter table public.pond_crop_cycles add column if not exists cycle_number integer;
with numbered as (
  select id, coalesce((select max(old.cycle_number) from public.pond_crop_cycles old
      where old.pond_id=c.pond_id),0) + row_number() over (
        partition by pond_id order by stocking_date,created_at,id) n
  from public.pond_crop_cycles c where cycle_number is null
)
update public.pond_crop_cycles c set cycle_number=n.n from numbered n where n.id=c.id;
alter table public.pond_crop_cycles alter column cycle_number set not null;
create unique index if not exists pond_cycle_number_unique on public.pond_crop_cycles(pond_id,cycle_number);
create table if not exists public.pond_cycle_counters (
  pond_id uuid primary key references public.ponds(id), last_number integer not null check(last_number>0)
);
alter table public.pond_cycle_counters enable row level security;
revoke all on public.pond_cycle_counters from public,anon,authenticated;
insert into public.pond_cycle_counters(pond_id,last_number)
  select pond_id,max(cycle_number) from public.pond_crop_cycles group by pond_id
on conflict(pond_id) do update set last_number=greatest(pond_cycle_counters.last_number,excluded.last_number);
create or replace function public.assign_pond_cycle_number() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_number integer;
begin
  if tg_op='UPDATE' then
    if new.cycle_number is distinct from old.cycle_number or new.pond_id is distinct from old.pond_id then
      raise exception 'Cycle number and pond cannot be changed' using errcode='22023';
    end if;
    return new;
  end if;
  perform 1 from public.ponds where id=new.pond_id for update;
  insert into public.pond_cycle_counters(pond_id,last_number) values(new.pond_id,1)
    on conflict(pond_id) do update set last_number=pond_cycle_counters.last_number+1
    returning last_number into v_number;
  new.cycle_number:=v_number;
  return new;
end $$;
revoke all on function public.assign_pond_cycle_number() from public,anon,authenticated;
drop trigger if exists assign_pond_cycle_number on public.pond_crop_cycles;
create trigger assign_pond_cycle_number before insert or update of cycle_number,pond_id
  on public.pond_crop_cycles for each row execute function public.assign_pond_cycle_number();

-- Older feed, treatment and sample tables did not store a crop foreign key.
-- Keep the assignment separately so dates can be corrected without silently
-- moving a saved record into a later cycle. No client may edit these links.
create table if not exists public.pond_cycle_record_links (
  source_table text not null,
  record_id text not null,
  crop_id uuid not null references public.pond_crop_cycles(id),
  primary key(source_table,record_id),
  check(source_table in ('pond_feed_entries','pond_application_entries','count_samples',
    'pond_feed_day_details','manual_expenses','harvests'))
);
create index if not exists pond_cycle_record_links_crop on public.pond_cycle_record_links(crop_id,source_table);
alter table public.pond_cycle_record_links enable row level security;
revoke all on public.pond_cycle_record_links from public,anon,authenticated;
alter table public.pond_cycle_record_links add column if not exists display_name_snapshot text;

-- Keep product labels with the history without updating the operational ledger
-- or firing its stock and biomass triggers during an upgrade.
create or replace function public.pond_cycle_feed_display_name(p_feed uuid,p_inventory uuid)
returns text language sql stable security definer set search_path='' as $$
  select coalesce(
    (select nullif(btrim(p.name),'') from public.inventory_products p where p.id=p_inventory),
    (select nullif(btrim(concat_ws(' ',p.brand,p.product_name)),'') from public.feed_products p where p.id=p_feed))
$$;
revoke all on function public.pond_cycle_feed_display_name(uuid,uuid) from public,anon,authenticated;

create or replace function public.resolve_legacy_pond_record_crop(
  p_pond uuid,p_day date,p_created timestamptz,p_initial_expense boolean default false
) returns uuid language sql stable security definer set search_path='' as $$
  select c.id from public.pond_crop_cycles c
  join public.ponds p on p.id=c.pond_id join public.farms f on f.id=p.farm_id
  where c.pond_id=p_pond and (
    (p_day>=c.stocking_date and (c.closed_at is null or p_day<=(c.closed_at at time zone f.timezone)::date))
    or (p_initial_expense and p_day<c.stocking_date and not exists(
      select 1 from public.pond_crop_cycles old where old.pond_id=p_pond
      and (old.stocking_date,old.created_at,old.id)<(c.stocking_date,c.created_at,c.id))))
  order by (p_created is not null and c.created_at<=p_created and
      (c.closed_at is null or c.closed_at>=p_created)) desc,
    c.stocking_date desc,c.created_at desc,c.id desc limit 1
$$;
revoke all on function public.resolve_legacy_pond_record_crop(uuid,date,timestamptz,boolean) from public,anon,authenticated;

insert into public.pond_cycle_record_links(source_table,record_id,crop_id)
select source_table,record_id,crop_id from (
 select 'pond_feed_entries'::text source_table,e.id::text record_id,
   public.resolve_legacy_pond_record_crop(e.pond_id,e.feed_date,e.created_at,false) crop_id from public.pond_feed_entries e
 union all select 'pond_application_entries',e.id::text,
   public.resolve_legacy_pond_record_crop(e.pond_id,coalesce(e.treatment_date,(e.application_date at time zone f.timezone)::date),e.created_at,false)
   from public.pond_application_entries e join public.ponds p on p.id=e.pond_id join public.farms f on f.id=p.farm_id
 union all select 'count_samples',e.id::text,
   public.resolve_legacy_pond_record_crop(e.pond_id,e.sample_date,e.created_at,false) from public.count_samples e
 union all select 'pond_feed_day_details',e.pond_id::text||':'||e.feed_date::text,
   public.resolve_legacy_pond_record_crop(e.pond_id,e.feed_date,null,false) from public.pond_feed_day_details e
 union all select 'manual_expenses',e.id::text,coalesce(e.crop_id,
   public.resolve_legacy_pond_record_crop(e.pond_id,e.expense_date,e.created_at,true)) from public.manual_expenses e
 union all select 'harvests',e.id::text,
   public.resolve_legacy_pond_record_crop(e.pond_id,e.harvest_date,e.created_at,false) from public.harvests e
) legacy where crop_id is not null on conflict(source_table,record_id) do nothing;

update public.pond_cycle_record_links l
set display_name_snapshot=public.pond_cycle_feed_display_name(e.feed_product_id,e.inventory_product_id)
from public.pond_feed_entries e
where l.source_table='pond_feed_entries' and l.record_id=e.id::text and l.display_name_snapshot is null;

create or replace function public.capture_pond_cycle_record_link() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_row jsonb; v_key text; v_crop uuid; v_pond uuid; v_day date; v_timezone text;
begin
  v_row:=case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end;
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
    return new;
  end if;
  v_pond:=(v_row->>'pond_id')::uuid;
  v_crop:=nullif(v_row->>'crop_id','')::uuid;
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
    insert into public.pond_cycle_record_links(source_table,record_id,crop_id,display_name_snapshot)
    values(tg_table_name,v_key,v_crop,case when tg_table_name='pond_feed_entries' then
      public.pond_cycle_feed_display_name(nullif(v_row->>'feed_product_id','')::uuid,
        nullif(v_row->>'inventory_product_id','')::uuid) end)
      on conflict(source_table,record_id) do nothing;
  end if;
  return new;
end $$;
revoke all on function public.capture_pond_cycle_record_link() from public,anon,authenticated;
do $$ declare t text; begin
 foreach t in array array['pond_feed_entries','pond_application_entries','count_samples','pond_feed_day_details','manual_expenses','harvests'] loop
  execute format('drop trigger if exists capture_pond_cycle_record_link on public.%I',t);
  execute format('create trigger capture_pond_cycle_record_link after insert or update or delete on public.%I for each row execute function public.capture_pond_cycle_record_link()',t);
 end loop;
end $$;

-- A new pond summary never authorizes moving a previous crop's entries,
-- including imports or a nursery restart on the same calendar day. Existing
-- write permissions remain unchanged; late harvest reconciliation is allowed.
create or replace function public.protect_pond_cycle_history_record() returns trigger
language plpgsql security definer set search_path='' as $$
declare v_old jsonb;v_new jsonb;v_key text;v_crop uuid;
begin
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
end $$;
revoke all on function public.protect_pond_cycle_history_record() from public,anon,authenticated;
do $$ declare t text; begin
 foreach t in array array['pond_feed_entries','pond_application_entries','count_samples','pond_feed_day_details','manual_expenses','harvests',
   'pond_seed_stockings','pond_tray_checks','pond_water_reports','pond_vibrio_reports','pond_harvest_records'] loop
  execute format('drop trigger if exists zzz_protect_pond_cycle_history_record on public.%I',t);
  execute format('create trigger zzz_protect_pond_cycle_history_record before update or delete on public.%I for each row execute function public.protect_pond_cycle_history_record()',t);
 end loop;
end $$;

-- Pond setup expenses can predate its first cycle. Bind them when that first
-- cycle is created after this upgrade, rather than waiting for an expense edit.
create or replace function public.bind_initial_pond_cycle_expenses() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.cycle_number=1 then
    insert into public.pond_cycle_record_links(source_table,record_id,crop_id)
    select 'manual_expenses',e.id::text,new.id from public.manual_expenses e
    where e.pond_id=new.pond_id and (e.crop_id is null or e.crop_id=new.id)
      and public.resolve_legacy_pond_record_crop(e.pond_id,e.expense_date,e.created_at,true)=new.id
    on conflict(source_table,record_id) do nothing;
  end if;
  return new;
end $$;
revoke all on function public.bind_initial_pond_cycle_expenses() from public,anon,authenticated;
drop trigger if exists bind_initial_pond_cycle_expenses on public.pond_crop_cycles;
create trigger bind_initial_pond_cycle_expenses after insert on public.pond_crop_cycles
  for each row execute function public.bind_initial_pond_cycle_expenses();

-- Opening feed is one balance through its cutoff. Raw daily rows remain
-- visible, but overlapping quantities are not added a second time.
create or replace function public.pond_cycle_history_feed_total(p_crop uuid) returns numeric
language sql stable security definer set search_path='' as $$
 select coalesce(c.previous_feed_kg,0)+coalesce((
   select sum(e.quantity_kg) from public.pond_feed_entries e
   join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text
   where l.crop_id=c.id and (c.previous_feed_kg is null or c.previous_feed_through is null or e.feed_date>c.previous_feed_through)
 ),0)+coalesce((select sum(case when t.destination_crop_id=c.id then t.inherited_feed_kg else -t.inherited_feed_kg end)
   from public.pond_nursery_transfers t where t.source_crop_id=c.id or t.destination_crop_id=c.id),0)
 from public.pond_crop_cycles c where c.id=p_crop
$$;
revoke all on function public.pond_cycle_history_feed_total(uuid) from public,anon,authenticated;

create or replace function public.get_pond_cycles(p_pond uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_rows jsonb;
begin
  if not public.can_access_pond(p_pond) then raise exception 'Pond access not granted' using errcode='42501'; end if;
  select coalesce(jsonb_agg(to_jsonb(c)||jsonb_build_object(
    'pond_name',p.name,'farm_name',f.name,'closed_date',(c.closed_at at time zone f.timezone)::date,
    'total_feed_kg',public.pond_cycle_history_feed_total(c.id),
    'total_seed',coalesce((select sum(s.total_pl) from public.pond_seed_stockings s where s.crop_id=c.id),0),
    'hatchery_name',coalesce(c.hatchery_name,(select s.supplier_name from public.pond_seed_stockings s where s.crop_id=c.id order by s.stocking_date,s.created_at,s.id limit 1)),
    'total_harvest_kg',coalesce((select sum(q.weight_kg) from public.pond_harvest_records q where q.crop_id=c.id),0)
      +coalesce((select sum(z.final_weight_kg) from public.harvests h join public.harvest_finalizations z on z.harvest_id=h.id
        join public.pond_cycle_record_links l on l.source_table='harvests' and l.record_id=h.id::text and l.crop_id=c.id
        where h.status='COMPLETED' and not exists(select 1 from public.pond_harvest_records q where q.crop_id=c.id and q.harvest_date=h.harvest_date)),0),
    'has_overlapping_harvests',exists(select 1 from public.harvests h
        join public.pond_cycle_record_links l on l.source_table='harvests' and l.record_id=h.id::text and l.crop_id=c.id
        where h.status='COMPLETED' and exists(select 1 from public.harvest_finalizations z where z.harvest_id=h.id)
        and exists(select 1 from public.pond_harvest_records q where q.crop_id=c.id and q.harvest_date=h.harvest_date)),
    'harvest_date',(select max(d) from (
      select q.harvest_date d from public.pond_harvest_records q where q.crop_id=c.id
      union all select h.harvest_date from public.harvests h join public.pond_cycle_record_links l
        on l.source_table='harvests' and l.record_id=h.id::text and l.crop_id=c.id
        where h.status='COMPLETED' and exists(select 1 from public.harvest_finalizations z where z.harvest_id=h.id)
    ) days)) order by c.cycle_number desc),'[]'::jsonb) into v_rows
  from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id join public.farms f on f.id=p.farm_id
  where c.pond_id=p_pond;
  return v_rows;
end $$;
revoke all on function public.get_pond_cycles(uuid) from public,anon,authenticated;
grant execute on function public.get_pond_cycles(uuid) to authenticated;

create or replace function public.get_pond_cycle_history(p_pond uuid,p_crop uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
 v_cycle public.pond_crop_cycles; v_financial boolean; v_cycle_json jsonb;
 v_feeds jsonb;v_apps jsonb;v_counts jsonb;v_feed_days jsonb;v_trays jsonb;v_water jsonb;
 v_micro jsonb;v_stock jsonb;v_harvest jsonb;v_transfers jsonb;v_expenses jsonb:='[]'::jsonb;v_fin jsonb:=null;
 v_feed_cost numeric;v_app_cost numeric;v_other numeric;v_transport numeric;v_seed numeric;
 v_revenue numeric;v_feed_kg numeric;v_feed_transfer numeric;
 v_unpriced_feed boolean;v_unpriced_apps boolean;v_unpriced_harvest boolean;v_app_transfer numeric;
 v_seed_transfer numeric;v_transport_transfer numeric;v_other_transfer numeric;
begin
 if not public.can_access_pond(p_pond) then raise exception 'Pond access not granted' using errcode='42501'; end if;
 select * into v_cycle from public.pond_crop_cycles where id=p_crop and pond_id=p_pond;
 if not found then raise exception 'Cycle does not belong to this pond' using errcode='22023'; end if;
 v_financial:=public.can_view_pond_financials(p_pond);
 select value into v_cycle_json from jsonb_array_elements(public.get_pond_cycles(p_pond)) where value->>'id'=p_crop::text;
 select coalesce(jsonb_agg((case when v_financial then to_jsonb(e) else to_jsonb(e)-'unit_price_snapshot'-'cost_snapshot' end)
   ||jsonb_build_object('crop_id',p_crop,'display_name_snapshot',l.display_name_snapshot,
     'feed_products',jsonb_build_object('brand',case when l.display_name_snapshot is null then fp.brand else '' end,
       'product_name',coalesce(l.display_name_snapshot,fp.product_name)))
   order by e.feed_date desc,e.session_number,e.id),'[]'::jsonb) into v_feeds
 from public.pond_feed_entries e join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text
 left join public.feed_products fp on fp.id=e.feed_product_id where l.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg((case when v_financial then to_jsonb(e) else to_jsonb(e)-'amount' end)
   ||jsonb_build_object('crop_id',p_crop) order by coalesce(e.treatment_date,e.application_date::date) desc,e.id),'[]'::jsonb) into v_apps
 from public.pond_application_entries e join public.pond_cycle_record_links l on l.source_table='pond_application_entries' and l.record_id=e.id::text where l.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e)||jsonb_build_object('crop_id',p_crop) order by e.sample_date desc,e.id),'[]'::jsonb) into v_counts
 from public.count_samples e join public.pond_cycle_record_links l on l.source_table='count_samples' and l.record_id=e.id::text where l.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e)||jsonb_build_object('crop_id',p_crop) order by e.feed_date desc),'[]'::jsonb) into v_feed_days
 from public.pond_feed_day_details e join public.pond_cycle_record_links l on l.source_table='pond_feed_day_details' and l.record_id=e.pond_id::text||':'||e.feed_date::text where l.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.feeding_date desc,e.feed_number,e.id),'[]'::jsonb) into v_trays from public.pond_tray_checks e where e.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.report_date desc,e.id),'[]'::jsonb) into v_water from public.pond_water_reports e where e.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.report_date desc,e.id),'[]'::jsonb) into v_micro from public.pond_vibrio_reports e where e.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(to_jsonb(e) order by e.stocking_date,e.created_at,e.id),'[]'::jsonb) into v_stock from public.pond_seed_stockings e where e.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg(row_data order by harvest_day desc,sort_id),'[]'::jsonb) into v_harvest from (
   select e.harvest_date as harvest_day,e.id sort_id,
     (case when v_financial then to_jsonb(e) else to_jsonb(e)-'price_per_kg'-'total_price'-'buyer_name' end)
     ||jsonb_build_object('source','QUICK_INPUT','status','RECORDED','revenue_excluded_from_estimate',false) row_data
     from public.pond_harvest_records e where e.crop_id=p_crop and e.pond_id=p_pond
   union all select h.harvest_date,h.id,jsonb_build_object('id',h.id,'pond_id',p_pond,'crop_id',p_crop,
     'harvest_date',h.harvest_date,'is_partial',false,'weight_kg',z.final_weight_kg,'count_per_kg',z.final_count,
     'notes','','source','DEAL_FINALIZATION','status',h.status,
     'revenue_excluded_from_estimate',exists(select 1 from public.pond_harvest_records q where q.crop_id=p_crop and q.harvest_date=h.harvest_date))
     ||case when v_financial then jsonb_build_object('price_per_kg',z.final_price_per_kg,'total_price',z.revenue) else '{}'::jsonb end
     from public.harvests h join public.harvest_finalizations z on z.harvest_id=h.id
     join public.pond_cycle_record_links l on l.source_table='harvests' and l.record_id=h.id::text
     where h.pond_id=p_pond and l.crop_id=p_crop and h.status='COMPLETED'
 ) recorded;
 select coalesce(jsonb_agg((to_jsonb(t)-'request_new_pond')||jsonb_build_object('other_pond_name',case when t.source_crop_id=p_crop then t.destination_name_snapshot else t.source_name_snapshot end)
   order by t.shift_date desc,t.id),'[]'::jsonb) into v_transfers from public.pond_nursery_transfers t
 where t.source_crop_id=p_crop or t.destination_crop_id=p_crop;
 if v_financial then
   select coalesce(jsonb_agg(to_jsonb(e) order by e.expense_date desc,e.id),'[]'::jsonb),coalesce(sum(e.amount),0),
     coalesce(sum(e.amount) filter(where lower(e.category) like '%transport%'),0),
     coalesce(sum(e.amount) filter(where lower(e.category) not like '%transport%' and (lower(e.category) like '%pl purchase%' or lower(e.category) like '%seed%' or lower(e.category) like '%postlarv%')),0)
     into v_expenses,v_other,v_transport,v_seed
   from public.manual_expenses e join public.pond_cycle_record_links l on l.source_table='manual_expenses' and l.record_id=e.id::text
   where l.crop_id=p_crop and e.pond_id=p_pond;
   select coalesce(sum(e.cost_snapshot),0),coalesce(sum(e.quantity_kg),0) into v_feed_cost,v_feed_kg
   from public.pond_feed_entries e join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text where l.crop_id=p_crop and e.pond_id=p_pond;
   select coalesce(sum(e.amount),0) into v_app_cost from public.pond_application_entries e join public.pond_cycle_record_links l on l.source_table='pond_application_entries' and l.record_id=e.id::text where l.crop_id=p_crop and e.pond_id=p_pond;
   select coalesce(sum(case when a.destination_crop_id=p_crop then a.feed_cost_rupees else -a.feed_cost_rupees end),0),
     coalesce(sum(case when a.destination_crop_id=p_crop then a.application_cost_rupees else -a.application_cost_rupees end),0),
     coalesce(sum(case when a.destination_crop_id=p_crop then a.pl_cost_rupees else -a.pl_cost_rupees end),0),
     coalesce(sum(case when a.destination_crop_id=p_crop then a.transport_cost_rupees else -a.transport_cost_rupees end),0),
     coalesce(sum(case when a.destination_crop_id=p_crop then a.other_cost_rupees else -a.other_cost_rupees end),0)
     into v_feed_transfer,v_app_transfer,v_seed_transfer,v_transport_transfer,v_other_transfer
     from public.pond_nursery_transfer_allocations a where a.source_crop_id=p_crop or a.destination_crop_id=p_crop;
   select coalesce(sum((e->>'total_price')::numeric),0) into v_revenue from jsonb_array_elements(v_harvest) e
     where not coalesce((e->>'revenue_excluded_from_estimate')::boolean,false);
   v_feed_kg:=public.pond_cycle_history_feed_total(p_crop);
   select exists(select 1 from jsonb_array_elements(v_feeds) e where nullif(e->>'cost_snapshot','') is null)
       or coalesce(v_cycle.previous_feed_kg,0)>coalesce((select sum((e->>'quantity_kg')::numeric)
         from jsonb_array_elements(v_feeds) e where nullif(e->>'cost_snapshot','') is not null
         and (v_cycle.previous_feed_through is null or (e->>'feed_date')::date<=v_cycle.previous_feed_through)),0),
     exists(select 1 from jsonb_array_elements(v_apps) e where nullif(e->>'amount','') is null),
     exists(select 1 from jsonb_array_elements(v_harvest) e where nullif(e->>'total_price','') is null
       and not coalesce((e->>'revenue_excluded_from_estimate')::boolean,false))
     into v_unpriced_feed,v_unpriced_apps,v_unpriced_harvest;
   v_fin:=jsonb_build_object('seed_and_transport_rupees',v_seed+v_transport+v_seed_transfer+v_transport_transfer,
     'other_manual_expenses_rupees',v_other-v_seed-v_transport+v_other_transfer,
     'total_feed_kg',v_feed_kg,'total_feed_cost_rupees',v_feed_cost+v_feed_transfer,
     'application_expenses_rupees',v_app_cost+v_app_transfer,'realized_harvest_revenue_rupees',v_revenue,
     'transportation_cost',v_transport+v_transport_transfer,
     'total_expenditure',v_feed_cost+v_feed_transfer+v_app_cost+v_app_transfer+v_other+v_seed_transfer+v_transport_transfer+v_other_transfer,
     'expenses',v_expenses,'has_unpriced_feed',v_unpriced_feed,
     'has_unpriced_applications',v_unpriced_apps,'has_unpriced_harvests',v_unpriced_harvest,
     'costs_complete',not(v_unpriced_feed or v_unpriced_apps));
 end if;
 return jsonb_build_object('cycle',v_cycle_json,'can_view_financials',v_financial,
   'feeds',v_feeds,'applications',v_apps,'counts',v_counts,'feed_days',v_feed_days,'trays',v_trays,
   'water_reports',v_water,'microbiology_reports',v_micro,'stockings',v_stock,'harvests',v_harvest,
   'transfers',v_transfers,'expenses',v_expenses,'financials',v_fin);
end $$;
revoke all on function public.get_pond_cycle_history(uuid,uuid) from public,anon,authenticated;
grant execute on function public.get_pond_cycle_history(uuid,uuid) to authenticated;

notify pgrst,'reload schema';
commit;
