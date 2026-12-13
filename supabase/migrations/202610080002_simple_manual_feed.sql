begin;

-- A manually named feed can be recorded before its price is known.
-- Keep financial columns private: the feed form reads operational columns only.
alter table public.pond_feed_entries alter column unit_price_snapshot drop not null;
create or replace function public.save_named_feed_record(
  p_pond_id uuid, p_feed_date date, p_feed_name text,
  p_sessions numeric[], p_total numeric,
  p_feeding_time time, p_notes text
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  pond public.ponds;
  usage public.inventory_usage;
  product public.feed_products;
  today date;
  amounts numeric[];
  i integer;
  previous_price numeric;
begin
  if not public.can_write_pond(p_pond_id) then
    raise exception 'Not authorized for this pond' using errcode = '42501';
  end if;
  select * into pond from public.ponds where id = p_pond_id for update;
  select (now() at time zone timezone)::date into today
    from public.farms where id = pond.farm_id;
  if pond.status is distinct from 'ACTIVE' or pond.stocking_date is null
      or coalesce(pond.total_stocked_pl, 0) <= 0 or p_feed_date is null
      or p_feed_date < pond.stocking_date or p_feed_date > today then
    raise exception 'Choose a feeding date during the active cycle';
  end if;
  if p_feed_name is null or length(btrim(p_feed_name)) not between 1 and 120
      or p_total is null or p_total <= 0 or p_total > 999999999
      or p_total <> round(p_total, 3)
      or array_length(p_sessions, 1) is distinct from 4
      or array_ndims(p_sessions) is distinct from 1
      or array_lower(p_sessions, 1) is distinct from 1
      or exists (select 1 from unnest(p_sessions) q
        where q is null or q < 0 or q > 999999999 or q <> round(q, 3))
      or p_feeding_time is null or p_notes is null or length(p_notes) > 200 then
    raise exception 'Check Feed Name, quantities, time and notes';
  end if;
  amounts := p_sessions || (p_total - (select sum(q) from unnest(p_sessions) q));
  if amounts[5] < 0 then raise exception 'Total day feed cannot be less than Feed 1–4'; end if;
  if (select count(distinct feed_product_id) from public.pond_feed_entries
        where pond_id = pond.id and feed_date = p_feed_date) > 1
      or exists (select 1 from public.pond_feed_entries
        where pond_id = pond.id and feed_date = p_feed_date and session_number > 4
          and not (session_number = 5 and session_label = 'Daily balance')) then
    raise exception 'Use Daily records for this multi-product day';
  end if;

  -- Preserve a recorded price when correcting the same manual feed.
  -- New names, dates, and inventory switches have no invented cost.
  select min(e.unit_price_snapshot) into previous_price
    from public.pond_feed_entries e join public.feed_products f on f.id = e.feed_product_id
    where e.pond_id = pond.id and e.feed_date = p_feed_date
      and e.inventory_product_id is null
      and f.stage in ('FARMER_MANUAL', 'FARMER_MANUAL_NAME')
      and btrim(f.brand || ' ' || case when f.stage='FARMER_MANUAL'
        then regexp_replace(f.product_name, '\s*\(manual\)$', '', 'i') else f.product_name end) = btrim(p_feed_name)
    having count(distinct e.unit_price_snapshot) = 1 and bool_and(e.unit_price_snapshot is not null);

  insert into public.feed_products(brand, product_name, stage, active)
    values ('', btrim(p_feed_name), 'FARMER_MANUAL_NAME', false)
    on conflict (brand, product_name) do nothing;
  select * into product from public.feed_products
    where brand = '' and product_name = btrim(p_feed_name);
  if product.stage is distinct from 'FARMER_MANUAL_NAME' then
    raise exception 'This product belongs to the admin catalog. Choose it from Feed Product.';
  end if;

  -- Switching Stock Yes to a manual product restores the old allocation in
  -- this same transaction before replacing that day's feed.
  select * into usage from public.inventory_usage
    where source_key = 'feed:' || pond.id || ':' || p_feed_date for update;
  if usage.id is not null then
    perform 1 from public.inventory_products where id = usage.product_id for update;
    perform public.resize_inventory_usage(usage.id, 0);
    delete from public.inventory_usage where id = usage.id;
  end if;
  perform set_config('aqualedger.inventory_write', 'yes', true);
  for i in 1..5 loop
    if amounts[i] > 0 then
      insert into public.pond_feed_entries(
        pond_id, feed_date, session_number, session_label, feed_product_id,
        quantity_kg, unit_price_snapshot, cost_snapshot, inventory_product_id, entered_by
      ) values (
        pond.id, p_feed_date, i, case when i = 5 then 'Daily balance' else 'Feed ' || i end,
        product.id, amounts[i], previous_price, round(amounts[i] * previous_price, 2), null, auth.uid()
      ) on conflict (pond_id, feed_date, session_number) do update set
        session_label = excluded.session_label, feed_product_id = excluded.feed_product_id,
        quantity_kg = excluded.quantity_kg, unit_price_snapshot = excluded.unit_price_snapshot,
        cost_snapshot = excluded.cost_snapshot, inventory_product_id = null,
        entered_by = auth.uid(), updated_at = now();
    else
      delete from public.pond_feed_entries
        where pond_id = pond.id and feed_date = p_feed_date and session_number = i;
    end if;
  end loop;
  insert into public.pond_feed_day_details(pond_id, feed_date, feeding_time, fasting, notes, entered_by)
    values (pond.id, p_feed_date, p_feeding_time, false, btrim(p_notes), auth.uid())
    on conflict (pond_id, feed_date) do update set
      feeding_time = excluded.feeding_time, fasting = false,
      notes = excluded.notes, entered_by = auth.uid();
  perform set_config('aqualedger.inventory_write', '', true);
  return product.id;
end $$;

revoke all on function public.save_named_feed_record(uuid,date,text,numeric[],numeric,time,text)
  from public, anon;
grant execute on function public.save_named_feed_record(uuid,date,text,numeric[],numeric,time,text)
  to authenticated;
notify pgrst, 'reload schema';
commit;
