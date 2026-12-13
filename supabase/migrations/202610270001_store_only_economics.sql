-- Only feed and treatment sourced From Store contribute recorded expenses.
-- Retain all quantities and raw historical snapshots; outside amounts are unknown
-- in financial responses, even when an older client saved a catalog/manual price.
begin;

do $$ begin
  if to_regprocedure('public.get_pond_cycle_history(uuid,uuid)') is null
     or to_regprocedure('public.shift_nursery_crop_with_measurements(uuid,uuid,uuid,bigint,date,numeric,numeric,text)') is null then
    raise exception 'Apply the BlueTrace 1.6.16 database update before this update.';
  end if;
end $$;

create or replace function public.get_pond_financials(p_pond uuid)
returns table(
  feed_cost numeric, application_cost numeric, other_expenses numeric,
  total_expenditure numeric, estimated_stock_value numeric
) language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.can_view_pond_financials(p_pond) and
     not public.is_platform_admin() then
    raise exception 'Financial access not granted' using errcode = '42501';
  end if;
  return query
  with physical as (
    select
      (select coalesce(sum(f.cost_snapshot), 0) from public.pond_feed_entries f
        where f.pond_id = p_pond and f.inventory_product_id is not null) as feed_amount,
      (select coalesce(sum(a.amount), 0) from public.pond_application_entries a
        where a.pond_id = p_pond and a.inventory_product_id is not null) as application_amount,
      (select coalesce(sum(e.amount), 0) from public.manual_expenses e
        where e.pond_id = p_pond) as other_amount
  ), inbound as (
    select coalesce(sum(a.feed_cost_rupees), 0) feed_amount,
      coalesce(sum(a.application_cost_rupees), 0) application_amount,
      coalesce(sum(a.pl_cost_rupees + a.transport_cost_rupees +
                   a.other_cost_rupees), 0) other_amount
    from public.pond_nursery_transfer_allocations a
    where a.destination_pond_id = p_pond
  ), outbound as (
    select coalesce(sum(a.feed_cost_rupees), 0) feed_amount,
      coalesce(sum(a.application_cost_rupees), 0) application_amount,
      coalesce(sum(a.pl_cost_rupees + a.transport_cost_rupees +
                   a.other_cost_rupees), 0) other_amount
    from public.pond_nursery_transfer_allocations a
    where a.source_pond_id = p_pond
  )
  select
    (physical.feed_amount + inbound.feed_amount - outbound.feed_amount)::numeric,
    (physical.application_amount + inbound.application_amount -
      outbound.application_amount)::numeric,
    (physical.other_amount + inbound.other_amount - outbound.other_amount)::numeric,
    (physical.feed_amount + physical.application_amount + physical.other_amount +
      inbound.feed_amount + inbound.application_amount + inbound.other_amount -
      outbound.feed_amount - outbound.application_amount -
      outbound.other_amount)::numeric,
    public.get_live_pond_stock_value(p_pond)
  from physical cross join inbound cross join outbound
  ;
end $$;

create or replace function public.get_pond_cycle_financials(p_pond uuid)
returns table(
  feed_cost numeric, application_cost numeric, other_expenses numeric,
  total_expenditure numeric, estimated_stock_value numeric,
  transportation_cost numeric
) language plpgsql stable security definer set search_path = '' as $$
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
        where a.pond_id = p_pond and a.inventory_product_id is not null and coalesce(a.treatment_date,
          (a.application_date at time zone (select timezone from crop))::date) >= (select stocking_date from crop)
        and coalesce(a.treatment_date, (a.application_date at time zone (select timezone from crop))::date)
          <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)) application_amount
  ), expenses as (
    select coalesce(sum(e.amount), 0) other_amount,
      coalesce(sum(e.amount) filter (where lower(e.category) like '%transport%'), 0) transport_amount
    from public.manual_expenses e where e.pond_id = p_pond
      and (e.crop_id is null or e.crop_id=(select id from crop)) and (
      not exists (select 1 from crop) or
      (e.expense_date <= coalesce((select (closed_at at time zone timezone)::date from crop), 'infinity'::date)
        and (e.expense_date >= (select stocking_date from crop) or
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
end $$;

-- A destination inherits unknown inputs as well as known Store money. Follow
-- crop ownership through each incoming transfer, stopping source records at that
-- transfer's date so a later parent activity cannot change an earlier child.
create or replace function public.pond_cycle_inherited_unpriced_costs(p_crop uuid)
returns table(has_unpriced_feed boolean,has_unpriced_applications boolean)
language sql stable security definer set search_path='' as $$
 with recursive ancestors(crop_id,through_date,path) as (
   select t.source_crop_id,t.shift_date,array[p_crop,t.source_crop_id]
   from public.pond_nursery_transfers t where t.destination_crop_id=p_crop
   union all
   select t.source_crop_id,t.shift_date,a.path||t.source_crop_id
   from ancestors a join public.pond_nursery_transfers t on t.destination_crop_id=a.crop_id
   where t.shift_date<=a.through_date and not t.source_crop_id=any(a.path)
 )
 select exists(
   select 1 from ancestors a join public.pond_crop_cycles c on c.id=a.crop_id
   where exists(
     select 1 from public.pond_feed_entries e
       join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text
     where l.crop_id=a.crop_id and e.feed_date<=a.through_date
       and (e.inventory_product_id is null or e.cost_snapshot is null)
   ) or coalesce(c.previous_feed_kg,0)>coalesce((
     select sum(e.quantity_kg) from public.pond_feed_entries e
       join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text
     where l.crop_id=a.crop_id and e.feed_date<=a.through_date
       and (c.previous_feed_through is null or e.feed_date<=c.previous_feed_through)
       and e.inventory_product_id is not null and e.cost_snapshot is not null
   ),0)
 ),exists(
   select 1 from ancestors a join public.pond_crop_cycles c on c.id=a.crop_id
     join public.ponds p on p.id=c.pond_id join public.farms f on f.id=p.farm_id
     join public.pond_cycle_record_links l on l.crop_id=c.id and l.source_table='pond_application_entries'
     join public.pond_application_entries e on e.id::text=l.record_id
   where coalesce(e.treatment_date,(e.application_date at time zone f.timezone)::date)<=a.through_date
     and (e.inventory_product_id is null or e.amount is null)
 )
$$;
revoke all on function public.pond_cycle_inherited_unpriced_costs(uuid) from public,anon,authenticated;

-- Mask only response amounts: saved outside snapshots stay available for audit.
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
 select coalesce(jsonb_agg((case when v_financial then to_jsonb(e)||case when e.inventory_product_id is null
     then jsonb_build_object('unit_price_snapshot',null,'cost_snapshot',null) else '{}'::jsonb end
     else to_jsonb(e)-'unit_price_snapshot'-'cost_snapshot' end)
   ||jsonb_build_object('crop_id',p_crop,'display_name_snapshot',l.display_name_snapshot,
     'feed_products',jsonb_build_object('brand',case when l.display_name_snapshot is null then fp.brand else '' end,
       'product_name',coalesce(l.display_name_snapshot,fp.product_name)))
   order by e.feed_date desc,e.session_number,e.id),'[]'::jsonb) into v_feeds
 from public.pond_feed_entries e join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text
 left join public.feed_products fp on fp.id=e.feed_product_id where l.crop_id=p_crop and e.pond_id=p_pond;
 select coalesce(jsonb_agg((case when v_financial then to_jsonb(e)||case when e.inventory_product_id is null
     then jsonb_build_object('amount',null) else '{}'::jsonb end
     else to_jsonb(e)-'amount' end)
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
     ||case when v_financial then jsonb_build_object('price_per_kg',z.final_price_per_kg,'total_price',z.revenue,
       'buyer_name',(select b.company_name from public.buyer_deals d join public.buyer_profiles b on b.id=d.buyer_id where d.id=h.deal_id)) else '{}'::jsonb end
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
   select coalesce(sum(e.cost_snapshot) filter(where e.inventory_product_id is not null),0),
     coalesce(sum(e.quantity_kg),0) into v_feed_cost,v_feed_kg
   from public.pond_feed_entries e join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text where l.crop_id=p_crop and e.pond_id=p_pond;
   select coalesce(sum(e.amount) filter(where e.inventory_product_id is not null),0) into v_app_cost from public.pond_application_entries e join public.pond_cycle_record_links l on l.source_table='pond_application_entries' and l.record_id=e.id::text where l.crop_id=p_crop and e.pond_id=p_pond;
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
   select v_unpriced_feed or inherited.has_unpriced_feed,
     v_unpriced_apps or inherited.has_unpriced_applications
     into v_unpriced_feed,v_unpriced_apps
     from public.pond_cycle_inherited_unpriced_costs(p_crop) inherited;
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

create or replace function public.get_inventory_pond_usage(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_farm_member(p_farm) then raise exception 'Farm access not granted' using errcode='42501'; end if;
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.stocking_date desc,s.pond_name) from (
 select c.id,c.pond_id,p.name pond_name,c.stocking_date,c.closed_at,
   coalesce((select sum(e.cost_snapshot) from public.pond_feed_entries e where e.pond_id=p.id and e.inventory_product_id is not null and e.feed_date>=c.stocking_date
     and (c.closed_at is null or e.feed_date<=(c.closed_at at time zone f.timezone)::date)),0)
   +coalesce((select sum(e.amount) from public.pond_application_entries e where e.pond_id=p.id and e.inventory_product_id is not null
     and coalesce(e.treatment_date,(e.application_date at time zone f.timezone)::date)>=c.stocking_date
     and (c.closed_at is null or coalesce(e.treatment_date,(e.application_date at time zone f.timezone)::date)<=(c.closed_at at time zone f.timezone)::date)),0) total_cost
 from public.pond_crop_cycles c join public.ponds p on p.id=c.pond_id join public.farms f on f.id=p.farm_id
 where p.farm_id=p_farm and public.can_view_pond_financials(p.id)) s),'[]'::jsonb);
end $$;

-- Store reports retain outside quantities as explicitly unpriced rows.
create or replace function public.get_inventory_crop_usage(p_crop uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c public.pond_crop_cycles; tz text;
begin
 select * into c from public.pond_crop_cycles where id=p_crop;
 if c.id is null or not public.can_view_pond_financials(c.pond_id) then raise exception 'Financial access not granted' using errcode='42501'; end if;
 select f.timezone into tz from public.ponds p join public.farms f on f.id=p.farm_id where p.id=c.pond_id;
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.activity_date desc,s.name) from (
 select e.feed_date activity_date, coalesce(ip.name,fp.brand||' '||fp.product_name) name,'Feed' source,'kg' unit,
   sum(e.quantity_kg) quantity,sum(e.cost_snapshot) filter(where e.inventory_product_id is not null) cost,ip.package_weight,ip.package_unit,
   e.inventory_product_id is not null from_inventory,'Feed' category,
   coalesce(ip.brand,nullif(fp.brand,'')) brand,coalesce(ip.feed_number,case when fp.product_name ~ '^Feed [1-5]$' then right(fp.product_name,1)::integer end) feed_number, bool_or(e.inventory_product_id is null or e.cost_snapshot is null) has_unpriced
 from public.pond_feed_entries e join public.feed_products fp on fp.id=e.feed_product_id
 left join public.inventory_products ip on ip.id=e.inventory_product_id
 where e.pond_id=c.pond_id and e.feed_date>=c.stocking_date and (c.closed_at is null or e.feed_date<=(c.closed_at at time zone tz)::date)
 group by e.feed_date,ip.name,fp.brand,fp.product_name,ip.package_weight,ip.package_unit,e.inventory_product_id,ip.brand,ip.feed_number
 union all
 select coalesce(e.treatment_date,(e.application_date at time zone tz)::date),e.display_name_snapshot,'Treatment',e.unit,e.quantity,
   case when e.inventory_product_id is not null then e.amount end,
   ip.package_weight,ip.package_unit,e.inventory_product_id is not null,
   coalesce(ip.category,'Other'),null::text,null::integer,e.inventory_product_id is null or e.amount is null
 from public.pond_application_entries e left join public.inventory_products ip on ip.id=e.inventory_product_id
 where e.pond_id=c.pond_id and coalesce(e.treatment_date,(e.application_date at time zone tz)::date)>=c.stocking_date
   and (c.closed_at is null or coalesce(e.treatment_date,(e.application_date at time zone tz)::date)<=(c.closed_at at time zone tz)::date)
 ) s),'[]'::jsonb);
end $$;

-- Batch totals keep their existing biological feed quantities and flag inherited unknown costs.
create or replace function public.get_store_batch_usage(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  c record;
  report jsonb;
  result jsonb := '[]'::jsonb;
  v_cost numeric;
  v_revenue numeric;
  v_overlap boolean;
  v_unpriced_harvest boolean;
  v_inherited_unpriced boolean;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Farm access not granted' using errcode='42501';
  end if;
  for c in
    select crop.*,p.name pond_name,f.timezone
      from public.pond_crop_cycles crop
      join public.ponds p on p.id=crop.pond_id
      join public.farms f on f.id=p.farm_id
      where p.farm_id=p_farm and public.can_view_pond_financials(p.id)
      order by crop.batch_month desc nulls last,p.name,crop.stocking_date,crop.id
  loop
    -- Use precisely the same recorded costs as the cycle detail page, including
    -- manual costs and signed nursery allocations. No estimated allowance.
    report := public.get_store_crop_report(c.id);
    select inherited.has_unpriced_feed or inherited.has_unpriced_applications
      into v_inherited_unpriced
      from public.pond_cycle_inherited_unpriced_costs(c.id) inherited;
    select coalesce(sum((r->>'cost')::numeric),0) into v_cost
      from jsonb_array_elements(report->'rows') r;
    select v_cost+coalesce(sum(value::numeric),0) into v_cost
      from jsonb_each_text(report->'expenses');
    select v_cost+coalesce(sum(value::numeric),0) into v_cost
      from jsonb_each_text(report->'transfers');

    -- Quick Input harvests already identify their crop. Completed buyer harvests
    -- use this crop's dates. Follow the existing pond history overlap policy:
    -- keep Quick Input revenue on dates present in both sources and flag review.
    select coalesce(sum(h.total_price),0),coalesce(bool_or(h.total_price is null),false)
      into v_revenue,v_unpriced_harvest
      from public.pond_harvest_records h where h.crop_id=c.id;
    select exists(
      select 1 from public.harvests h
      where h.pond_id=c.pond_id and h.status='COMPLETED'
        and h.harvest_date>=c.stocking_date
        and h.harvest_date<=(report->>'end_date')::date
        and exists(select 1 from public.pond_harvest_records q
          where q.crop_id=c.id and q.harvest_date=h.harvest_date)
    ) into v_overlap;
    select v_revenue+coalesce(sum(f.revenue),0) into v_revenue
      from public.harvests h join public.harvest_finalizations f on f.harvest_id=h.id
      where h.pond_id=c.pond_id and h.status='COMPLETED'
        and h.harvest_date>=c.stocking_date
        and h.harvest_date<=(report->>'end_date')::date
        and not exists(select 1 from public.pond_harvest_records q
          where q.crop_id=c.id and q.harvest_date=h.harvest_date);

    result := result || jsonb_build_array(jsonb_build_object(
      'id',c.id,'pond_id',c.pond_id,'pond_name',c.pond_name,
      'stocking_date',c.stocking_date,'closed_at',c.closed_at,
      'batch_month',c.batch_month,'feed_kg',coalesce((select sum((r->>'quantity')::numeric) from jsonb_array_elements(report->'rows') r where r->>'source'='Feed'),0),'total_cost',round(v_cost,2),
      'revenue',round(v_revenue,2),
      'has_unpriced',exists(select 1 from jsonb_array_elements(report->'rows') r
        where r->>'cost' is null or coalesce((r->>'has_unpriced')::boolean,false))
        or v_inherited_unpriced
        or coalesce(c.previous_feed_kg,0)>coalesce((
          select sum(e.quantity_kg) from public.pond_feed_entries e
          join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text
          where l.crop_id=c.id and e.inventory_product_id is not null and e.cost_snapshot is not null
            and (c.previous_feed_through is null or e.feed_date<=c.previous_feed_through)
        ),0),
      'has_unpriced_harvest',v_unpriced_harvest,
      'has_overlapping_harvests',v_overlap));
  end loop;
  return result;
end $$;

revoke all on function public.get_pond_financials(uuid),public.get_pond_cycle_financials(uuid),
  public.get_pond_cycle_history(uuid,uuid),public.get_inventory_pond_usage(uuid),public.get_inventory_crop_usage(uuid),
  public.get_store_batch_usage(uuid)
  from public,anon,authenticated;
grant execute on function public.get_pond_financials(uuid),public.get_pond_cycle_financials(uuid),
  public.get_pond_cycle_history(uuid,uuid),public.get_inventory_pond_usage(uuid),public.get_inventory_crop_usage(uuid),
  public.get_store_batch_usage(uuid)
  to authenticated;

notify pgrst,'reload schema';
commit;
