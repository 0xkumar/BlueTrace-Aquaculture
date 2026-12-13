-- Carry only Store purchase costs through nursery transfers. Outside feed kg
-- remain part of biological history; original recorded prices stay untouched.
begin;

create or replace function public.preview_nursery_shift(
  p_source_pond_id uuid,
  p_destination_pond_id uuid,
  p_shifted_pl bigint,
  p_shift_date date
) returns jsonb language plpgsql stable security definer set search_path = '' as $$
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
    where pond_id = v_source.id and (crop_id is null or crop_id=v_crop.id) and (
      expense_date >= v_source.stocking_date or not exists (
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
      coalesce(e.treatment_date, (e.application_date at time zone v_timezone)::date) >= v_source.stocking_date and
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
end $$;

create or replace function public.reconcile_nursery_feed_after_edit(
  p_pond_id uuid, p_feed_date date
) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_transfer public.pond_nursery_transfers;
  v_feed_kg numeric;
  v_feed_cost numeric;
  v_new_kg numeric;
  v_new_cost numeric;
  v_old_cost numeric;
  v_ratio numeric;
begin
  for v_transfer in
    select * from public.pond_nursery_transfers
    where source_pond_id = p_pond_id and shift_date >= p_feed_date
    order by shift_date, created_at, id for update
  loop
    select coalesce(sum(f.quantity_kg), 0),
           coalesce(sum(f.cost_snapshot) filter (where f.inventory_product_id is not null), 0)
      into v_feed_kg, v_feed_cost
      from public.pond_feed_entries f
      join public.pond_cycle_record_links l
        on l.source_table='pond_feed_entries' and l.record_id=f.id::text
      where f.pond_id = p_pond_id
        and l.crop_id=v_transfer.source_crop_id
        and f.feed_date <= v_transfer.shift_date;
    select v_feed_kg + coalesce(sum(t.inherited_feed_kg), 0)
      into v_feed_kg from public.pond_nursery_transfers t
      where t.destination_crop_id = v_transfer.source_crop_id;
    select v_feed_cost + coalesce(sum(a.feed_cost_rupees), 0)
      into v_feed_cost from public.pond_nursery_transfer_allocations a
      where a.destination_crop_id = v_transfer.source_crop_id;

    v_ratio := v_transfer.pl_shifted::numeric /
               v_transfer.source_original_stocked_pl;
    v_new_kg := round(v_feed_kg * v_ratio, 3);
    v_new_cost := round(v_feed_cost * v_ratio, 2);
    select a.feed_cost_rupees into v_old_cost
      from public.pond_nursery_transfer_allocations a
      where a.transfer_id = v_transfer.id for update;
    if v_transfer.inherited_feed_kg is distinct from v_new_kg or
       v_old_cost is distinct from v_new_cost then
      update public.pond_nursery_transfers
        set inherited_feed_kg = v_new_kg where id = v_transfer.id;
      update public.pond_nursery_transfer_allocations
        set feed_cost_rupees = v_new_cost
        where transfer_id = v_transfer.id;
      perform public.reconcile_nursery_feed_after_edit(
        v_transfer.destination_pond_id, p_feed_date
      );
    end if;
  end loop;
end $$;

-- Internal recalculation also repairs allocations already carrying an outside
-- price. Each crop has one incoming nursery transfer, so changes propagate
-- along the same acyclic source/destination chain used for inherited feed.
create or replace function public.reconcile_nursery_store_costs(p_crop uuid)
returns void language plpgsql security definer set search_path='' as $$
declare
  t public.pond_nursery_transfers;
  c public.pond_crop_cycles;
  tz text;
  feed numeric;
  applications numeric;
  incoming_feed numeric;
  incoming_apps numeric;
  ratio numeric;
  changed uuid;
begin
  select * into c from public.pond_crop_cycles where id=p_crop;
  if c.id is null then return; end if;
  select f.timezone into tz from public.ponds p
    join public.farms f on f.id=p.farm_id where p.id=c.pond_id;
  select coalesce(sum(a.feed_cost_rupees),0),coalesce(sum(a.application_cost_rupees),0)
    into incoming_feed,incoming_apps from public.pond_nursery_transfer_allocations a
    where a.destination_crop_id=p_crop;
  for t in select * from public.pond_nursery_transfers
    where source_crop_id=p_crop order by shift_date,created_at,id for update
  loop
    select coalesce(sum(e.cost_snapshot),0) into feed
      from public.pond_feed_entries e
      join public.pond_cycle_record_links l
        on l.source_table='pond_feed_entries' and l.record_id=e.id::text
      where e.pond_id=c.pond_id and l.crop_id=p_crop
        and e.feed_date<=t.shift_date
        and e.inventory_product_id is not null;
    select coalesce(sum(e.amount),0) into applications
      from public.pond_application_entries e
      join public.pond_cycle_record_links l
        on l.source_table='pond_application_entries' and l.record_id=e.id::text
      where e.pond_id=c.pond_id and l.crop_id=p_crop
        and coalesce(e.treatment_date,(e.application_date at time zone tz)::date)
          <=t.shift_date
        and e.inventory_product_id is not null;
    ratio:=t.pl_shifted::numeric/t.source_original_stocked_pl;
    feed:=round((feed+incoming_feed)*ratio,2);
    applications:=round((applications+incoming_apps)*ratio,2);
    changed:=null;
    update public.pond_nursery_transfer_allocations a
      set feed_cost_rupees=feed,application_cost_rupees=applications
      where a.transfer_id=t.id and
        (a.feed_cost_rupees is distinct from feed or a.application_cost_rupees is distinct from applications)
      returning a.transfer_id into changed;
    if changed is not null then
      perform public.reconcile_nursery_store_costs(t.destination_crop_id);
    end if;
  end loop;
end $$;

-- Feed already reconciles biological kg after each correction. This companion
-- trigger keeps both monetary categories correct after Store/source switches,
-- treatment date changes, edits and deletions, including downstream ponds.
create or replace function public.reconcile_nursery_store_entry_change()
returns trigger language plpgsql security definer set search_path='' as $$
declare crop uuid; pond uuid;
begin
  for pond in
    select distinct id from unnest(case
      when tg_op='DELETE' then array[old.pond_id]
      when tg_op='INSERT' then array[new.pond_id]
      else array[old.pond_id,new.pond_id] end) id order by id
  loop
    for crop in select distinct t.source_crop_id from public.pond_nursery_transfers t
      where t.source_pond_id=pond
    loop
      perform public.reconcile_nursery_store_costs(crop);
    end loop;
  end loop;
  if tg_op='DELETE' then return old; end if;
  return new;
end $$;
revoke all on function public.reconcile_nursery_store_costs(uuid),
  public.reconcile_nursery_store_entry_change() from public,anon,authenticated;

drop trigger if exists reconcile_nursery_store_entry_change on public.pond_feed_entries;
create trigger reconcile_nursery_store_entry_change
  after insert or update or delete on public.pond_feed_entries
  for each row execute function public.reconcile_nursery_store_entry_change();
drop trigger if exists reconcile_nursery_store_entry_change on public.pond_application_entries;
create trigger reconcile_nursery_store_entry_change
  after insert or update or delete on public.pond_application_entries
  for each row execute function public.reconcile_nursery_store_entry_change();

-- Serialize the upgrade with record/transfer writers. Reprice root crops first;
-- recursion repairs descendants. This touches derived feed/application money
-- only, preserving PL, transport, other expenses, transfer quantities and kg.
lock table public.pond_feed_entries,public.pond_application_entries,
  public.pond_nursery_transfers,public.pond_nursery_transfer_allocations
  in share row exclusive mode;
do $$ declare crop uuid; begin
  for crop in select distinct t.source_crop_id from public.pond_nursery_transfers t
    where not exists(select 1 from public.pond_nursery_transfers parent
      where parent.destination_crop_id=t.source_crop_id)
  loop
    perform public.reconcile_nursery_store_costs(crop);
  end loop;
  -- A root already at the correct cost can still have an old descendant.
  for crop in select distinct source_crop_id from public.pond_nursery_transfers
  loop
    perform public.reconcile_nursery_store_costs(crop);
  end loop;
end $$;
notify pgrst,'reload schema';
commit;
