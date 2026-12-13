-- Preserve farmer-entered biomass and shrimp size alongside the stock transfer.
-- Existing transfers retain NULL measurements rather than guessed weights.
begin;
do $$ begin
  if to_regprocedure('public.get_pond_cycle_history(uuid,uuid)') is null
     or not exists (select 1 from information_schema.columns where table_schema='public'
       and table_name='pond_cycle_record_links' and column_name='category_snapshot') then
    raise exception 'Apply the BlueTrace 1.6.9 database update before this update.';
  end if;
end $$;
alter table public.pond_nursery_transfers
  add column if not exists shifted_weight_kg numeric(14,3),
  add column if not exists shrimp_size_value numeric(14,4),
  add column if not exists shrimp_size_unit text;
alter table public.pond_nursery_transfers
  drop constraint if exists nursery_shift_measurements_check;
alter table public.pond_nursery_transfers
  add constraint nursery_shift_measurements_check check (
    (shifted_weight_kg is null and shrimp_size_value is null and shrimp_size_unit is null)
    or (shifted_weight_kg is not null and shrimp_size_value is not null and shrimp_size_unit is not null
      and shifted_weight_kg > 0 and shifted_weight_kg <= 100000000
      and shrimp_size_value > 0 and shrimp_size_value <= 100000000
      and shrimp_size_unit in ('g','count')
      and pl_shifted = round(case when shrimp_size_unit='g'
        then shifted_weight_kg * 1000 / shrimp_size_value
        else shifted_weight_kg * shrimp_size_value end))
  );

-- This wrapper keeps the proven owner checks, physical-pond locks, allocation,
-- archived crop links and transactional/idempotent behavior of the existing RPC.
create or replace function public.shift_nursery_crop_with_measurements(
  p_request_id uuid, p_source_pond_id uuid, p_destination_pond_id uuid,
  p_shifted_pl bigint, p_shift_date date,
  p_shifted_weight_kg numeric, p_shrimp_size_value numeric, p_shrimp_size_unit text
) returns uuid language plpgsql security definer set search_path='' as $$
declare v_destination uuid; v_existing public.pond_nursery_transfers;
begin
  if p_destination_pond_id is null then
    raise exception 'Choose an existing destination pond' using errcode='22023';
  end if;
  if p_shifted_weight_kg is null or p_shrimp_size_value is null or p_shrimp_size_unit is null
     or p_shifted_weight_kg <= 0 or p_shifted_weight_kg > 100000000
     or p_shrimp_size_value <= 0 or p_shrimp_size_value > 100000000
     or p_shrimp_size_unit not in ('g','count')
     or round(p_shifted_weight_kg,3) <> p_shifted_weight_kg
     or round(p_shrimp_size_value,4) <> p_shrimp_size_value then
    raise exception 'Enter valid shrimp size and shifted weight' using errcode='22023';
  end if;
  if p_shifted_pl is null or p_shifted_pl <> round(case when p_shrimp_size_unit='g'
       then p_shifted_weight_kg*1000/p_shrimp_size_value
       else p_shifted_weight_kg*p_shrimp_size_value end) then
    raise exception 'Total shrimp must match the size and shifted weight' using errcode='22023';
  end if;
  -- Same lock order as shift_nursery_crop: physical ponds, then request id.
  perform 1 from public.ponds where id in (p_source_pond_id,p_destination_pond_id)
    order by id for update;
  perform pg_advisory_xact_lock(hashtextextended(p_request_id::text,0));
  select * into v_existing from public.pond_nursery_transfers where id=p_request_id;
  if found and (v_existing.shifted_weight_kg is distinct from p_shifted_weight_kg
    or v_existing.shrimp_size_value is distinct from p_shrimp_size_value
    or v_existing.shrimp_size_unit is distinct from p_shrimp_size_unit) then
    raise exception 'This shifting request was already used with different measurements'
      using errcode='22023';
  end if;
  v_destination := public.shift_nursery_crop(p_request_id,p_source_pond_id,
    p_destination_pond_id,null,p_shifted_pl,p_shift_date);
  update public.pond_nursery_transfers set shifted_weight_kg=p_shifted_weight_kg,
    shrimp_size_value=p_shrimp_size_value,shrimp_size_unit=p_shrimp_size_unit
    where id=p_request_id;
  return v_destination;
end $$;
revoke all on function public.shift_nursery_crop_with_measurements(uuid,uuid,uuid,bigint,date,numeric,numeric,text)
  from public,anon,authenticated;
grant execute on function public.shift_nursery_crop_with_measurements(uuid,uuid,uuid,bigint,date,numeric,numeric,text)
  to authenticated;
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
     'harvest_date',h.harvest_date,'created_at',h.created_at,'is_partial',false,'weight_kg',z.final_weight_kg,'count_per_kg',z.final_count,
     'notes','','source','DEAL_FINALIZATION','status',h.status,
     'revenue_excluded_from_estimate',exists(select 1 from public.pond_harvest_records q where q.crop_id=p_crop and q.harvest_date=h.harvest_date))
     ||case when v_financial then jsonb_build_object('price_per_kg',z.final_price_per_kg,'total_price',z.revenue) else '{}'::jsonb end
     from public.harvests h join public.harvest_finalizations z on z.harvest_id=h.id
     join public.pond_cycle_record_links l on l.source_table='harvests' and l.record_id=h.id::text
     where h.pond_id=p_pond and l.crop_id=p_crop and h.status='COMPLETED'
 ) recorded;
 select coalesce(jsonb_agg((to_jsonb(t)-'request_new_pond')||jsonb_build_object('other_pond_name',case when t.source_crop_id=p_crop then t.destination_name_snapshot else t.source_name_snapshot end,
     'crop_started_on',(select coalesce(c.culture_origin_date,c.stocking_date) from public.pond_crop_cycles c where c.id=t.source_crop_id))
     ||case when v_financial then jsonb_build_object('cost_carried_rupees',
       (select a.feed_cost_rupees+a.pl_cost_rupees+a.transport_cost_rupees+a.application_cost_rupees+a.other_cost_rupees
        from public.pond_nursery_transfer_allocations a where a.transfer_id=t.id)) else '{}'::jsonb end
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
     'feed_cost_transfer_rupees',v_feed_transfer,'application_cost_transfer_rupees',v_app_transfer,
     'seed_and_transport_transfer_rupees',v_seed_transfer+v_transport_transfer,'other_expense_transfer_rupees',v_other_transfer,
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
