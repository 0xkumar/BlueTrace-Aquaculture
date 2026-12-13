begin;

-- Stock quantity stays available to farm members. Supplier prices retain the
-- existing owner-only permission used by inventory receipts and history.
create or replace function public.get_inventory_stock(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  v_prices boolean;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Farm access not granted' using errcode='42501';
  end if;
  v_prices:=public.owns_inventory_farm(p_farm);
  return coalesce((
    select jsonb_agg(to_jsonb(s) order by s.category,s.name) from (
      select p.*,
        greatest(coalesce(t.quantity,0),coalesce(sum(r.remaining),0)) total,
        coalesce(sum(r.remaining),0) remaining,
        coalesce(sum(r.quantity),0) purchased_total,
        -- Each remaining receipt keeps its original purchase rate, matching
        -- FIFO usage/removals. Retain precision until the UI formats money.
        case when not v_prices then null
          when bool_or(r.remaining>0 and
            (r.quantity is null or r.quantity<=0 or r.remaining>r.quantity
              or r.total_cost is null or r.total_cost<0)) then null
          else coalesce(sum(r.remaining*r.total_cost/nullif(r.quantity,0)),0)
        end remaining_value
      from public.inventory_products p
      left join public.inventory_receipts r on r.product_id=p.id
      left join public.inventory_stock_totals t on t.product_id=p.id
      where p.farm_id=p_farm
      group by p.id,t.quantity
    ) s
  ),'[]'::jsonb);
end $$;

revoke all on function public.get_inventory_stock(uuid) from public,anon,authenticated;
grant execute on function public.get_inventory_stock(uuid) to authenticated;
notify pgrst,'reload schema';
commit;
