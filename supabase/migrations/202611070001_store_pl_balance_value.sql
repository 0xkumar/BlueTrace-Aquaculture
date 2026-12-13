-- The PL quantity ledger and its carrying-value ledger are separate. Return
-- the authoritative value alongside quantities while preserving owner-only
-- supplier prices. No records or valuation snapshots need to be rewritten.
begin;

create or replace function public.get_store_pl_balance(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare v_purchased numeric; v_bonus numeric; v_cost numeric;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Farm access not granted' using errcode='42501';
  end if;
  select coalesce(sum(case when removing then -purchased_pl else purchased_pl end),0),
    coalesce(sum(case when removing then -bonus_pl else bonus_pl end),0)
    into v_purchased,v_bonus from public.store_pl_records where farm_id=p_farm;
  if public.owns_inventory_farm(p_farm) then
    select coalesce(sum(cost_delta),0) into v_cost
      from public.store_pl_cost_movements where farm_id=p_farm;
  end if;
  -- A decimal string avoids losing paise when balances cross the JSON integer
  -- precision limit. Null means prices are unavailable, rather than zero cost.
  return jsonb_build_object('purchased_pl',v_purchased,'bonus_pl',v_bonus,
    'total_pl',v_purchased+v_bonus,'remaining_cost',v_cost::text);
end $$;
revoke all on function public.get_store_pl_balance(uuid) from public,anon,authenticated;
grant execute on function public.get_store_pl_balance(uuid) to authenticated;

notify pgrst,'reload schema';
commit;
