-- BlueTrace 1.6.9 database update from 1.6.3.
-- Prerequisite: BlueTrace 1.6.3 database update (and its 1.6.0 prerequisite) applied.
-- Captures treatment categories for the selected-cycle overview.
-- No operational ledger, stock, PL, feed quantity, or financial amount is changed.
-- Run the entire file as one new SQL Editor query. Atomic and safe to rerun.
begin;

do $$ begin
  if to_regprocedure('public.get_pond_cycle_history(uuid,uuid)') is null
     or to_regclass('public.pond_cycle_record_links') is null
     or not coalesce(pg_get_functiondef(to_regprocedure('public.refresh_feed_derived_biomass(uuid)')) ~ 'doc\s*<=\s*45',false) then
    raise exception 'Apply the BlueTrace 1.6.3 database update before this 1.6.9 update.';
  end if;
end $$;

-- These protected history fields do not fire operational stock/biomass triggers.
-- The captured flag distinguishes an intentionally unknown category from a row
-- still awaiting upgrade; a rerun must not guess unknown legacy categories.
alter table public.pond_cycle_record_links
  add column if not exists category_snapshot text,
  add column if not exists category_snapshot_captured boolean not null default false;

create or replace function public.pond_cycle_application_category(p_inventory uuid,p_pond uuid)
returns text language sql stable security definer set search_path='' as $$
  select nullif(btrim(i.category),'')
  from public.inventory_products i join public.ponds p on p.farm_id=i.farm_id
  where i.id=p_inventory and p.id=p_pond
$$;
revoke all on function public.pond_cycle_application_category(uuid,uuid) from public,anon,authenticated;

update public.pond_cycle_record_links l
set category_snapshot=public.pond_cycle_application_category(e.inventory_product_id,e.pond_id),
    category_snapshot_captured=true
from public.pond_application_entries e
where l.source_table='pond_application_entries' and l.record_id=e.id::text
  and not l.category_snapshot_captured;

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
    insert into public.pond_cycle_record_links(source_table,record_id,crop_id,display_name_snapshot,category_snapshot,category_snapshot_captured)
    values(tg_table_name,v_key,v_crop,case when tg_table_name='pond_feed_entries' then
      public.pond_cycle_feed_display_name(nullif(v_row->>'feed_product_id','')::uuid,
        nullif(v_row->>'inventory_product_id','')::uuid) end,
      case when tg_table_name='pond_application_entries' then
        public.pond_cycle_application_category(nullif(v_row->>'inventory_product_id','')::uuid,v_pond) end,
      tg_table_name='pond_application_entries')
      on conflict(source_table,record_id) do nothing;
  end if;
  return new;
end $$;
revoke all on function public.capture_pond_cycle_record_link() from public,anon,authenticated;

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
   ||jsonb_build_object('crop_id',p_crop,'category_snapshot',l.category_snapshot) order by coalesce(e.treatment_date,e.application_date::date) desc,e.id),'[]'::jsonb) into v_apps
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
