-- Preserve physical ponds, opening feed, and atomic nursery accounting.
begin;

-- Exact stock counts remain the allocation denominator. Extra stored precision
-- also permits a valid transfer leaving just one shrimp in a very large crop.
alter table public.pond_nursery_transfers alter column share_percent type numeric(12,8);

create or replace function public.nursery_crop_totals(p_crop uuid,p_through date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare c public.pond_crop_cycles; tz text; feed numeric; feed_cost numeric;
 apps numeric; seed numeric; transport numeric; other numeric; incoming record;
begin
 select * into strict c from public.pond_crop_cycles where id=p_crop;
 select f.timezone into tz from public.ponds p join public.farms f on f.id=p.farm_id where p.id=c.pond_id;
 select case when c.previous_feed_kg is not null and
   (c.previous_feed_through is null or p_through>=c.previous_feed_through)
   then c.previous_feed_kg else 0 end + coalesce(sum(e.quantity_kg) filter(where
     c.previous_feed_kg is null or c.previous_feed_through is null or
     p_through<c.previous_feed_through or e.feed_date>c.previous_feed_through),0),
   coalesce(sum(e.cost_snapshot) filter(where e.inventory_product_id is not null),0)
 into feed,feed_cost from public.pond_feed_entries e
 join public.pond_cycle_record_links l on l.source_table='pond_feed_entries' and l.record_id=e.id::text and l.crop_id=c.id
 where e.pond_id=c.pond_id and e.feed_date<=p_through;
 select coalesce(sum(e.amount) filter(where e.inventory_product_id is not null),0) into apps
 from public.pond_application_entries e join public.pond_cycle_record_links l
 on l.source_table='pond_application_entries' and l.record_id=e.id::text and l.crop_id=c.id
 where e.pond_id=c.pond_id and coalesce(e.treatment_date,(e.application_date at time zone tz)::date)<=p_through;
 select coalesce(sum(e.amount) filter(where lower(e.category) like '%pl purchase%' or lower(e.category) like '%seed%'),0),
   coalesce(sum(e.amount) filter(where lower(e.category) like '%transport%'),0),
   coalesce(sum(e.amount) filter(where lower(e.category) not like '%pl purchase%' and lower(e.category) not like '%seed%' and lower(e.category) not like '%transport%'),0)
 into seed,transport,other from public.manual_expenses e join public.pond_cycle_record_links l
 on l.source_table='manual_expenses' and l.record_id=e.id::text and l.crop_id=c.id
 where e.pond_id=c.pond_id and (e.expense_date<=p_through or e.description in (
   'Total PL price entered during pond creation','Transportation and other expenses entered during pond creation',
   'Total PL price for pond setup','Transportation and other expenses for pond setup'));
 select coalesce(sum(t.inherited_feed_kg),0) kg,coalesce(sum(a.feed_cost_rupees),0) feed,
   coalesce(sum(a.application_cost_rupees),0) apps,coalesce(sum(a.pl_cost_rupees),0) seed,
   coalesce(sum(a.transport_cost_rupees),0) transport,coalesce(sum(a.other_cost_rupees),0) other
 into incoming from public.pond_nursery_transfers t
 left join public.pond_nursery_transfer_allocations a on a.transfer_id=t.id
 where t.destination_crop_id=c.id and t.shift_date<=p_through;
 return jsonb_build_object('feed_kg',feed+incoming.kg,'feed_cost',feed_cost+incoming.feed,
   'application_cost',apps+incoming.apps,'pl_cost',seed+incoming.seed,
   'transport_cost',transport+incoming.transport,'other_cost',other+incoming.other);
end $$;
revoke all on function public.nursery_crop_totals(uuid,date) from public,anon,authenticated;

create or replace function public.reconcile_nursery_crop(p_crop uuid,p_seen uuid[] default '{}'::uuid[])
returns void language plpgsql security definer set search_path='' as $$
declare t public.pond_nursery_transfers; totals jsonb; ratio numeric;
begin
 if p_crop is null then return; end if;
 if p_crop=any(p_seen) then raise exception 'The saved nursery transfers contain a cycle. Contact support.' using errcode='22023'; end if;
 perform 1 from public.farms f join public.ponds p on p.farm_id=f.id
   join public.pond_crop_cycles c on c.pond_id=p.id where c.id=p_crop for update of f;
 -- Backdated entries must leave historical balances in date order too.
 with ordered as (select id,source_original_stocked_pl-coalesce(sum(pl_shifted) over(
   order by shift_date,created_at,id rows between unbounded preceding and 1 preceding),0) remaining
   from public.pond_nursery_transfers where source_crop_id=p_crop)
 update public.pond_nursery_transfers saved_transfer set source_remaining_pl_before=o.remaining
   from ordered o where saved_transfer.id=o.id and saved_transfer.source_remaining_pl_before is distinct from o.remaining;
 for t in select * from public.pond_nursery_transfers where source_crop_id=p_crop order by shift_date,created_at,id for update loop
   totals:=public.nursery_crop_totals(p_crop,t.shift_date);
   ratio:=t.pl_shifted::numeric/t.source_original_stocked_pl;
   if least((totals->>'feed_cost')::numeric,(totals->>'application_cost')::numeric,
     (totals->>'pl_cost')::numeric,(totals->>'transport_cost')::numeric,(totals->>'other_cost')::numeric)<0 then
     raise exception 'This correction would create a negative carried nursery cost' using errcode='22023';
   end if;
   update public.pond_nursery_transfers set inherited_feed_kg=round((totals->>'feed_kg')::numeric*ratio,3)
     where id=t.id and inherited_feed_kg is distinct from round((totals->>'feed_kg')::numeric*ratio,3);
   update public.pond_nursery_transfer_allocations set
     feed_cost_rupees=round((totals->>'feed_cost')::numeric*ratio,2),
     application_cost_rupees=round((totals->>'application_cost')::numeric*ratio,2),
     pl_cost_rupees=round((totals->>'pl_cost')::numeric*ratio,2),
     transport_cost_rupees=round((totals->>'transport_cost')::numeric*ratio,2),
     other_cost_rupees=round((totals->>'other_cost')::numeric*ratio,2)
     where transfer_id=t.id;
   perform public.reconcile_nursery_crop(t.destination_crop_id,p_seen||p_crop);
 end loop;
end $$;
revoke all on function public.reconcile_nursery_crop(uuid,uuid[]) from public,anon,authenticated;

create or replace function public.reconcile_store_costs_after_reprice(p_crop uuid,p_seen uuid[] default '{}'::uuid[])
returns void language plpgsql security definer set search_path='' as $$
begin perform public.reconcile_nursery_crop(p_crop,p_seen); end $$;
create or replace function public.reconcile_nursery_store_costs(p_crop uuid)
returns void language plpgsql security definer set search_path='' as $$
begin perform public.reconcile_nursery_crop(p_crop); end $$;
create or replace function public.reconcile_nursery_feed_after_edit(p_pond_id uuid,p_feed_date date)
returns void language plpgsql security definer set search_path='' as $$
declare crop uuid;
begin
 for crop in select distinct source_crop_id from public.pond_nursery_transfers
   where source_pond_id=p_pond_id and shift_date>=p_feed_date order by source_crop_id loop
   perform public.reconcile_nursery_crop(crop);
 end loop;
end $$;
revoke all on function public.reconcile_store_costs_after_reprice(uuid,uuid[]),
 public.reconcile_nursery_store_costs(uuid),public.reconcile_nursery_feed_after_edit(uuid,date) from public,anon,authenticated;

-- This runs after the canonical cycle link is captured. Both sides of a date
-- or category correction are recalculated, including already closed children.
create or replace function public.reconcile_nursery_expense_change() returns trigger
language plpgsql security definer set search_path='' as $$
declare c uuid; row_data jsonb;
begin
 if tg_op='DELETE' and public.farm_reset_deleting(to_jsonb(old)) then return old; end if;
 for row_data in select value from jsonb_array_elements(case when tg_op='INSERT' then jsonb_build_array(to_jsonb(new))
   when tg_op='DELETE' then jsonb_build_array(to_jsonb(old)) else jsonb_build_array(to_jsonb(old),to_jsonb(new)) end) loop
   c:=coalesce((row_data->>'crop_id')::uuid,public.resolve_legacy_pond_record_crop(
     (row_data->>'pond_id')::uuid,(row_data->>'expense_date')::date,(row_data->>'created_at')::timestamptz,true));
   perform public.reconcile_nursery_crop(c);
 end loop;
 if tg_op='DELETE' then return old; end if; return new;
end $$;
revoke all on function public.reconcile_nursery_expense_change() from public,anon,authenticated;
drop trigger if exists zz_reconcile_nursery_expense on public.manual_expenses;
create trigger zz_reconcile_nursery_expense after insert or update or delete on public.manual_expenses
 for each row execute function public.reconcile_nursery_expense_change();

create or replace function public.preview_nursery_shift(p_source_pond_id uuid,p_destination_pond_id uuid,p_shifted_pl bigint,p_shift_date date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare s public.ponds; d public.ponds; c public.pond_crop_cycles; original bigint; remaining bigint;
 today date; tz text; origin date; ratio numeric; totals jsonb;
begin
 if not public.has_app_data_access() then raise exception 'Active farm access required' using errcode='42501'; end if;
 select * into s from public.ponds where id=p_source_pond_id;
 if not found or not exists(select 1 from public.farms f where f.id=s.farm_id and f.owner_user_id=auth.uid() and f.archived_at is null) then
   raise exception 'Only the farm owner can shift this crop' using errcode='42501'; end if;
 select * into c from public.pond_crop_cycles where pond_id=s.id and closed_at is null;
 if s.status<>'ACTIVE' or s.stocking_date is null or c.id is null then
   raise exception 'Choose a stocked, active source pond' using errcode='22023'; end if;
 select f.timezone,(now() at time zone f.timezone)::date into tz,today from public.farms f where f.id=s.farm_id;
 if p_shift_date is null or p_shift_date<coalesce(s.nursery_effective_date,s.stocking_date) or p_shift_date>today then
   raise exception 'Choose a shifting date during the active source crop' using errcode='22023'; end if;
 if coalesce(c.previous_feed_kg,0)>0 and p_shift_date<c.previous_feed_through then
   raise exception 'Choose a shifting date on or after the recorded previous feed cutoff' using errcode='22023'; end if;
 if p_destination_pond_id is not null then
   select * into d from public.ponds where id=p_destination_pond_id;
   if not found or d.id=s.id or d.farm_id<>s.farm_id then raise exception 'Choose another pond in the same farm' using errcode='22023'; end if;
   if d.status='CLOSED' and d.closed_at is not null and p_shift_date<(d.closed_at at time zone tz)::date then
     raise exception 'Shifting date must be on or after the destination was closed' using errcode='22023'; end if;
 end if;
 select source_original_stocked_pl into original from public.pond_nursery_transfers where source_crop_id=c.id order by created_at,id limit 1;
 original:=coalesce(original,s.total_stocked_pl);
 select original-coalesce(sum(pl_shifted),0) into remaining from public.pond_nursery_transfers where source_crop_id=c.id;
 if p_shifted_pl is null or p_shifted_pl<1 or p_shifted_pl>=remaining then
   raise exception 'Shift fewer than the % shrimp remaining in the source pond',greatest(remaining,0) using errcode='22023'; end if;
 ratio:=p_shifted_pl::numeric/original;
 if round(ratio*100,6)=0 then raise exception 'Transfer Quantity is Too small' using errcode='22023'; end if;
 totals:=public.nursery_crop_totals(c.id,p_shift_date);
 origin:=coalesce(s.culture_origin_date,s.stocking_date);
 return jsonb_build_object('share_percent',round(ratio*100,8),'source_original_stocked_pl',original,
 'source_remaining_pl_before',remaining,'source_remaining_pl_after',remaining-p_shifted_pl,
 'inherited_feed_kg',round((totals->>'feed_kg')::numeric*ratio,3),
 'inherited_feed_cost_rupees',round((totals->>'feed_cost')::numeric*ratio,2),
 'inherited_pl_cost_rupees',round((totals->>'pl_cost')::numeric*ratio,2),
 'inherited_transport_cost_rupees',round((totals->>'transport_cost')::numeric*ratio,2),
 'inherited_application_cost_rupees',round((totals->>'application_cost')::numeric*ratio,2),
 'inherited_other_cost_rupees',round((totals->>'other_cost')::numeric*ratio,2),
 'doc_on_shift_date',p_shift_date-origin,'doc_next_day',p_shift_date-origin+1,
 'destination_needs_close',p_destination_pond_id is not null and not(d.status='CLOSED' or
   (d.status='ACTIVE' and d.total_stocked_pl=0 and not exists(select 1 from public.pond_crop_cycles where pond_id=d.id and closed_at is null))));
end $$;

-- Reuse the selected physical destination.

create or replace function public.shift_nursery_crop(
  p_request_id uuid,
  p_source_pond_id uuid,
  p_destination_pond_id uuid,
  p_new_pond jsonb,
  p_shifted_pl bigint,
  p_shift_date date
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_source public.ponds;
  v_target public.ponds;
  v_existing public.pond_nursery_transfers;
  v_source_crop public.pond_crop_cycles;
  v_destination_pond_id uuid;
  v_destination_crop_id uuid;
  v_quote jsonb;
  v_origin date;
  v_name text;
  v_trays integer;
  v_boundary jsonb;
  v_location text;
begin
  if p_request_id is null or p_source_pond_id is null then
    raise exception 'Choose a source pond and try again'
      using errcode = '22023';
  end if;
  -- Match Store corrections: farm first, then physical ponds in stable order.
  perform 1 from public.farms f join public.ponds p on p.farm_id=f.id
    where p.id=p_source_pond_id and f.owner_user_id=auth.uid() and f.archived_at is null for update of f;
  -- The row lock serializes simultaneous transfers from the same stock. Lock
  -- both physical ponds in one stable order to avoid reciprocal deadlocks.
  perform 1 from public.ponds
    where id in (p_source_pond_id, p_destination_pond_id)
    order by id for update;
  select * into v_source from public.ponds where id = p_source_pond_id;
  if not found or not public.has_app_data_access() or not exists (
    select 1 from public.farms f where f.id = v_source.farm_id
      and f.owner_user_id = auth.uid() and f.archived_at is null
  ) then
    raise exception 'Only the farm owner can shift this crop'
      using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_request_id::text, 0));
  select * into v_existing from public.pond_nursery_transfers
    where id = p_request_id;
  if found then
    if v_existing.source_pond_id <> p_source_pond_id or
       v_existing.previous_destination_pond_id is distinct from
         p_destination_pond_id or
       v_existing.request_new_pond is distinct from p_new_pond or
       v_existing.pl_shifted <> p_shifted_pl or
       v_existing.shift_date <> p_shift_date or
       v_existing.entered_by <> auth.uid() then
      raise exception 'This shifting request was already used with different details'
        using errcode = '22023';
    end if;
    return v_existing.destination_pond_id;
  end if;
  if (p_destination_pond_id is null) = (p_new_pond is null) then
    raise exception 'Choose a new pond or an existing pond'
      using errcode = '22023';
  end if;

  select * into v_source_crop from public.pond_crop_cycles
    where pond_id = v_source.id and closed_at is null for update;
  v_quote := public.preview_nursery_shift(
    p_source_pond_id, p_destination_pond_id, p_shifted_pl, p_shift_date
  );
  v_origin := coalesce(v_source.culture_origin_date, v_source.stocking_date);

  if p_destination_pond_id is null then
    if jsonb_typeof(p_new_pond) is distinct from 'object' then
      raise exception 'Complete the new pond details' using errcode = '22023';
    end if;
    v_name := btrim(p_new_pond->>'name');
    v_trays := (p_new_pond->>'check_tray_count')::integer;
    v_boundary := p_new_pond->'boundary_geojson';
    v_location := nullif(btrim(p_new_pond->>'location_text'), '');
    if v_name is null or char_length(v_name) not between 1 and 120 or
       v_trays is null or v_trays not between 1 and 100 or
       v_boundary is null or
       (v_location is not null and char_length(v_location) > 160) then
      raise exception 'Enter pond name, 1–100 check trays and pond location'
        using errcode = '22023';
    end if;
    if exists (
      select 1 from public.ponds p where p.farm_id = v_source.farm_id
        and lower(btrim(p.name)) = lower(v_name)
        and p.status <> 'CLOSED'
    ) then
      raise exception 'A pond with this name already exists in this farm'
        using errcode = '23505';
    end if;
    -- This also gives a precise error for a self-intersecting or tiny map.
    perform public.calculate_pond_boundary(v_boundary);
  else
    select * into v_target from public.ponds
      where id = p_destination_pond_id;
    if not found or v_target.farm_id <> v_source.farm_id or
       v_target.id = v_source.id then
      raise exception 'Choose another pond in the same farm'
        using errcode = '22023';
    end if;
    if (v_quote->>'destination_needs_close')::boolean then
      raise exception 'Close the existing pond cycle before shifting into it'
        using errcode = '22023';
    end if;
    if v_target.area_square_meters is null then
      raise exception 'Set the destination pond size first'
        using errcode = '22023';
    end if;
    if exists (
      select 1 from public.buyer_deals d where d.pond_id = v_target.id
        and d.status in ('REQUESTED','CONFIRMED','HARVESTING',
                         'RECONCILIATION','DISPUTED')
    ) then
      raise exception 'Complete or withdraw the destination buyer deal first'
        using errcode = '22023';
    end if;
    v_name := v_target.name;
    v_trays := coalesce(nullif(v_target.check_tray_count, 0), v_source.check_tray_count);
    v_boundary := v_target.boundary_geojson;
    v_location := v_target.location_text;
  end if;

  -- Existing destinations keep their permanent identity and all map/access
  -- metadata. Only current crop summaries change; historical cycles stay linked.
  if p_destination_pond_id is not null then
    v_destination_pond_id:=p_destination_pond_id;
    update public.ponds set status='ACTIVE',closed_at=null,species=v_source.species,
      stocking_date=p_shift_date,culture_origin_date=v_origin,nursery_effective_date=p_shift_date,
      purchased_pl=0,bonus_pl=0,initial_survival_percent=100,check_tray_count=v_trays,
      planned_total_seed=p_shifted_pl,planned_stocking_date=p_shift_date,
      hatchery_name=coalesce(v_source_crop.hatchery_name,v_source.hatchery_name)
      where id=v_destination_pond_id;
  else
  -- Insert unstocked so the initial-stock trigger cannot invent a purchase.
  insert into public.ponds(
    farm_id, name, species, stocking_date, culture_origin_date,
    nursery_effective_date, location_text, purchased_pl, bonus_pl,
    initial_survival_percent, check_tray_count, planned_total_seed,
    planned_stocking_date, boundary_geojson, created_by,
    area, area_unit, depth, depth_unit
  ) values (
    v_source.farm_id, v_name, v_source.species, p_shift_date, v_origin,
    p_shift_date, v_location, 0, 0, 100, v_trays, p_shifted_pl,
    p_shift_date, v_boundary, auth.uid(),
    v_target.area, v_target.area_unit, v_target.depth, v_target.depth_unit
  ) returning id into v_destination_pond_id;
  end if;
  insert into public.pond_crop_cycles(
    pond_id, species, stocking_date, culture_origin_date,
    effective_start_date,check_tray_count,hatchery_name,batch_month,crop_name
  ) values (
    v_destination_pond_id, v_source.species, p_shift_date, v_origin,
    p_shift_date,v_trays,coalesce(v_source_crop.hatchery_name,v_source.hatchery_name),
    v_source_crop.batch_month,v_source_crop.crop_name
  ) returning id into v_destination_crop_id;

  insert into public.pond_nursery_transfers(
    id, source_pond_id, source_crop_id, destination_pond_id,
    destination_crop_id, previous_destination_pond_id, shift_date,
    pl_shifted, source_original_stocked_pl, source_remaining_pl_before,
    share_percent, inherited_feed_kg, source_name_snapshot,
    destination_name_snapshot, request_new_pond, entered_by
  ) values (
    p_request_id, v_source.id, v_source_crop.id, v_destination_pond_id,
    v_destination_crop_id, p_destination_pond_id, p_shift_date,
    p_shifted_pl, (v_quote->>'source_original_stocked_pl')::bigint,
    (v_quote->>'source_remaining_pl_before')::bigint,
    (v_quote->>'share_percent')::numeric,
    (v_quote->>'inherited_feed_kg')::numeric, v_source.name, v_name,
    p_new_pond, auth.uid()
  );
  insert into public.pond_nursery_transfer_allocations(
    transfer_id, source_pond_id, source_crop_id, destination_pond_id,
    destination_crop_id, feed_cost_rupees, pl_cost_rupees,
    transport_cost_rupees, application_cost_rupees, other_cost_rupees
  ) values (
    p_request_id, v_source.id, v_source_crop.id, v_destination_pond_id,
    v_destination_crop_id,
    (v_quote->>'inherited_feed_cost_rupees')::numeric,
    (v_quote->>'inherited_pl_cost_rupees')::numeric,
    (v_quote->>'inherited_transport_cost_rupees')::numeric,
    (v_quote->>'inherited_application_cost_rupees')::numeric,
    (v_quote->>'inherited_other_cost_rupees')::numeric
  );
  insert into public.pond_seed_stockings(
    crop_id, pond_id, pond_name_snapshot, source_kind, source_transfer_id,
    supplier_name, purchased_pl, bonus_pl, stocking_date, entered_by,
    request_key
  ) values (
    v_destination_crop_id, v_destination_pond_id, v_name, 'TRANSFER',
    p_request_id, 'Transferred from ' || v_source.name, p_shifted_pl, 0,
    p_shift_date, auth.uid(), p_request_id
  );
  update public.ponds set purchased_pl = p_shifted_pl
    where id = v_destination_pond_id;

  insert into public.farm_member_pond_access(
    farm_member_id, pond_id, permission_level
  ) select a.farm_member_id, v_destination_pond_id, a.permission_level
    from public.farm_member_pond_access a
    where a.pond_id = coalesce(p_destination_pond_id, v_source.id)
    on conflict do nothing;
  insert into public.audit_logs(
    actor_user_id, action, entity_type, entity_id, after_json
  ) values (
    auth.uid(), 'NURSERY_SHIFTED', 'pond_nursery_transfer', p_request_id,
    jsonb_build_object('source_pond_id', v_source.id,
      'destination_pond_id', v_destination_pond_id,
      'shift_date', p_shift_date, 'pl_shifted', p_shifted_pl)
  );
  perform public.reconcile_nursery_crop(v_source_crop.id);
  insert into public.pond_metric_snapshots(pond_id,calculated_at,calculation_payload_json)
    values(v_destination_pond_id,clock_timestamp(),jsonb_build_object('method','NEW_CYCLE','crop_id',v_destination_crop_id));
  perform public.refresh_feed_derived_biomass(v_source.id);
  perform public.refresh_feed_derived_biomass(v_destination_pond_id);
  return v_destination_pond_id;
end $$;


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
  perform 1 from public.farms f join public.ponds p on p.farm_id=f.id
    where p.id=p_source_pond_id and f.owner_user_id=auth.uid() and f.archived_at is null for update of f;
  -- Same lock order as shift_nursery_crop: farm, physical ponds, request id.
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

-- Serialize this writer with transfers and Store price corrections.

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
  perform 1 from public.farms f join public.ponds lock_pond on lock_pond.farm_id=f.id
    where lock_pond.id=p_pond for update of f;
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

-- Serialize this writer with transfers and Store price corrections.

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
  perform 1 from public.farms f join public.ponds lock_pond on lock_pond.farm_id=f.id
    where lock_pond.id=p_pond for update of f;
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

-- Serialize this writer with transfers and Store price corrections.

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
  perform 1 from public.farms f join public.ponds lock_pond on lock_pond.farm_id=f.id
    where lock_pond.id=p_pond for update of f;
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

-- Serialize this writer with transfers and Store price corrections.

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
  perform 1 from public.farms f join public.ponds lock_pond on lock_pond.farm_id=f.id
    where lock_pond.id=p_pond for update of f;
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


create or replace function public.move_preparation_for_nursery_stocking() returns trigger
language plpgsql security definer set search_path='' as $$
declare sid uuid; bind_setting text; inventory_setting text; inline_setting text;
 c public.pond_crop_cycles;
begin
 if new.previous_destination_pond_id is null or new.previous_destination_pond_id=new.destination_pond_id then return new; end if;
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

-- Repair monetary/feed shares on recorded crop links. Pond UUIDs and historical
-- records are never merged or deleted by this upgrade.
do $$ declare crop uuid; begin
 for crop in select distinct source_crop_id from public.pond_nursery_transfers order by source_crop_id loop
   perform public.reconcile_nursery_crop(crop);
 end loop;
end $$;
notify pgrst,'reload schema';
commit;
