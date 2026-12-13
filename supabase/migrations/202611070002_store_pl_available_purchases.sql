-- Project available PL back onto its original purchases. PL carrying values
-- remain weighted-average; this quantity-only projection does not revalue or
-- rewrite the ledger. Purchased and bonus PL are allocated separately in FIFO
-- insertion order, matching the two independently protected stock balances.
begin;

create or replace function public.get_store_pl_available_purchases(p_farm uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare
  r record;
  v_ids uuid[]:='{}'::uuid[];
  v_purchased bigint[]:='{}'::bigint[];
  v_bonus bigint[]:='{}'::bigint[];
  v_crops jsonb:='{}'::jsonb;
  v_crop jsonb;
  v_allocation jsonb;
  v_need_purchased bigint;
  v_need_bonus bigint;
  v_take_purchased bigint;
  v_take_bonus bigint;
  v_is_return boolean;
  v_result jsonb:='[]'::jsonb;
  i integer;
begin
  if not public.is_farm_member(p_farm) then
    raise exception 'Farm access not granted' using errcode='42501';
  end if;

  for r in
    select s.id,s.removing,s.purchased_pl,s.bonus_pl,s.cycle_edit_request_id,
      coalesce(e.crop_id,k.crop_id) crop_id
    from public.store_pl_records s
    left join public.pond_cycle_edit_requests e on e.id=s.cycle_edit_request_id
    left join public.pond_seed_stockings k on k.request_key=s.id
    where s.farm_id=p_farm order by s.created_at,s.id
  loop
    v_is_return:=not r.removing and r.cycle_edit_request_id is not null;
    if not r.removing and not v_is_return then
      v_ids:=array_append(v_ids,r.id);
      v_purchased:=array_append(v_purchased,r.purchased_pl);
      v_bonus:=array_append(v_bonus,r.bonus_pl);
      continue;
    end if;

    v_need_purchased:=r.purchased_pl;
    v_need_bonus:=r.bonus_pl;
    v_crop:=coalesce(v_crops->r.crop_id::text,'{}'::jsonb);
    if cardinality(v_ids)>0 then
      for i in 1..cardinality(v_ids) loop
        exit when v_need_purchased=0 and v_need_bonus=0;
        v_allocation:=coalesce(v_crop->v_ids[i]::text,'[0,0]'::jsonb);
        if v_is_return then
          -- A reduced pond allocation restores its supplying purchases, even
          -- when newer purchases were made after the original stocking.
          v_take_purchased:=least(v_need_purchased,(v_allocation->>0)::bigint);
          v_take_bonus:=least(v_need_bonus,(v_allocation->>1)::bigint);
          v_purchased[i]:=v_purchased[i]+v_take_purchased;
          v_bonus[i]:=v_bonus[i]+v_take_bonus;
          v_allocation:=jsonb_build_array((v_allocation->>0)::bigint-v_take_purchased,
            (v_allocation->>1)::bigint-v_take_bonus);
        else
          v_take_purchased:=least(v_need_purchased,v_purchased[i]);
          v_take_bonus:=least(v_need_bonus,v_bonus[i]);
          v_purchased[i]:=v_purchased[i]-v_take_purchased;
          v_bonus[i]:=v_bonus[i]-v_take_bonus;
          v_allocation:=jsonb_build_array((v_allocation->>0)::bigint+v_take_purchased,
            (v_allocation->>1)::bigint+v_take_bonus);
        end if;
        if r.crop_id is not null then
          v_crop:=jsonb_set(v_crop,array[v_ids[i]::text],v_allocation);
        end if;
        v_need_purchased:=v_need_purchased-v_take_purchased;
        v_need_bonus:=v_need_bonus-v_take_bonus;
      end loop;
    end if;
    if v_need_purchased<>0 or v_need_bonus<>0 then
      raise exception 'PL availability does not match its stock ledger. Contact support' using errcode='22023';
    end if;
    if r.crop_id is not null then
      v_crops:=jsonb_set(v_crops,array[r.crop_id::text],v_crop);
    end if;
  end loop;

  if cardinality(v_ids)>0 then
    for i in 1..cardinality(v_ids) loop
      if v_purchased[i]+v_bonus[i]>0 then
        v_result:=v_result||jsonb_build_array(jsonb_build_object('id',v_ids[i],
          'remaining_purchased_pl',v_purchased[i],'remaining_bonus_pl',v_bonus[i],
          'remaining_quantity',v_purchased[i]+v_bonus[i]));
      end if;
    end loop;
  end if;
  return v_result;
end $$;
revoke all on function public.get_store_pl_available_purchases(uuid) from public,anon,authenticated;
grant execute on function public.get_store_pl_available_purchases(uuid) to authenticated;

notify pgrst,'reload schema';
commit;
