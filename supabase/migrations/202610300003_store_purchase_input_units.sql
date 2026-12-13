begin;

-- Purchase history returns the original entered quantity and unit without
-- exposing the request payload or changing owner-only price permissions.
create or replace function public.get_store_stock_history(
  p_farm uuid, p_offset integer default 0, p_limit integer default 100
) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  v_prices boolean;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Farm access not granted' using errcode='42501';
  end if;
  if p_offset is null or p_offset<0 or p_limit is null or p_limit not between 1 and 200 then
    raise exception 'Invalid history page' using errcode='22023';
  end if;
  v_prices := public.owns_inventory_farm(p_farm);
  return coalesce((
    select jsonb_agg(
      to_jsonb(h) - case when v_prices then array[]::text[] else array['total_cost'] end
      order by h.received_at desc,h.fifo_sequence desc,h.id desc
    ) from (
      select r.id,r.product_id,r.quantity,r.previous_quantity,r.quantity_after,
        r.received_at,r.record_date,r.fifo_sequence,r.entered_by,
        coalesce(r.record_date,(r.received_at at time zone coalesce(f.timezone,'Asia/Kolkata'))::date) purchase_date,
        coalesce(r.actor_name_snapshot,nullif(btrim(actor.full_name),''),'Name not recorded') actor_name,
        r.actor_role_snapshot actor_role,p.name,p.category,p.unit,p.brand,
        p.feed_number,p.feed_code,p.package_weight,p.package_unit,
        case when jsonb_typeof(r.request_payload)='array'
          and jsonb_typeof(r.request_payload->5)='number'
          then (r.request_payload->>5)::numeric end purchase_quantity,
        case when jsonb_typeof(r.request_payload)='array'
          and jsonb_typeof(r.request_payload->6)='string'
          then r.request_payload->>6 end purchase_unit,
        case when v_prices then r.total_cost else null end total_cost
      from public.inventory_receipts r
      join public.inventory_products p on p.id=r.product_id
      join public.farms f on f.id=p.farm_id
      left join public.profiles actor on actor.id=r.entered_by
      where p.farm_id=p_farm
      order by r.received_at desc,r.fifo_sequence desc,r.id desc
      limit p_limit offset p_offset
    ) h
  ),'[]'::jsonb);
end $$;

revoke all on function public.get_store_stock_history(uuid,integer,integer) from public,anon,authenticated;
grant execute on function public.get_store_stock_history(uuid,integer,integer) to authenticated;

commit;
